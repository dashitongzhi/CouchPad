package com.kral.lazydeck

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.*
import android.bluetooth.le.*
import android.content.pm.PackageManager
import android.os.*
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

@SuppressLint("MissingPermission")
internal class BleChannelHandler(private val activity: Activity, messenger: BinaryMessenger) :
    EventChannel.StreamHandler {
    companion object {
        const val PERMISSION_CODE = 0x6801
        private val SERVICE = UUID.fromString("68000001-8e22-4b11-9c33-123456789abc")
        private val RX = UUID.fromString("68000002-8e22-4b11-9c33-123456789abc")
        private val TX = UUID.fromString("68000003-8e22-4b11-9c33-123456789abc")
        private val CCCD = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
    }

    private val main = Handler(Looper.getMainLooper())
    private val methods = MethodChannel(messenger, "com.kral.lazydeck/ble")
    private val events = EventChannel(messenger, "com.kral.lazydeck/ble_events")
    private var sink: EventChannel.EventSink? = null
    private var session: Session? = null
    private var waiting = false
    private var wanted = false
    private val permissions = arrayOf(Manifest.permission.BLUETOOTH_CONNECT,
        Manifest.permission.BLUETOOTH_ADVERTISE)

    init {
        events.setStreamHandler(this)
        methods.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> result.success(start())
                "stop" -> { stop(); result.success(true) }
                "send" -> result.success((call.arguments as? ByteArray)?.let { session?.send(it) } == true)
                else -> result.notImplemented()
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        if (session?.peer != null) emit("connected")
    }

    override fun onCancel(arguments: Any?) { sink = null }

    private fun emit(type: String) { sink?.success(mapOf("type" to type)) }

    private fun fail(message: String): Boolean {
        sink?.success(mapOf("type" to "error", "message" to message))
        stop()
        return false
    }

    private fun permitted() = Build.VERSION.SDK_INT < 31 ||
        permissions.all { activity.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    fun permissionResult() {
        waiting = false
        if (!wanted) return
        if (permitted()) start() else fail("Bluetooth permission denied")
    }

    private fun start(): Boolean {
        wanted = true
        if (session != null || waiting) return true
        try {
            if (!permitted()) {
                waiting = true
                activity.requestPermissions(permissions, PERMISSION_CODE)
                return true
            }
            val manager = activity.getSystemService(BluetoothManager::class.java)
                ?: return fail("Bluetooth unavailable")
            val advertiser = manager.adapter?.bluetoothLeAdvertiser
                ?: return fail("Bluetooth off or BLE advertising unavailable")
            val next = Session(advertiser)
            session = next
            return next.open(manager) || fail("Cannot open BLE service")
        } catch (e: RuntimeException) {
            waiting = false
            return fail(e.toString())
        }
    }

    private fun stop() {
        wanted = false
        waiting = false
        val old = session
        session = null
        old?.close()
    }

    fun dispose() {
        stop()
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        sink = null
    }

    private inner class Session(private val advertiser: BluetoothLeAdvertiser) : BluetoothGattServerCallback() {
        private var server: BluetoothGattServer? = null
        private val tx = BluetoothGattCharacteristic(TX, BluetoothGattCharacteristic.PROPERTY_NOTIFY, 0)
        var peer: BluetoothDevice? = null
            private set
        private val queue = ArrayDeque<ByteArray>()
        private var busy = false

        // Ignore binder callbacks from a previous start/stop cycle.
        private fun post(action: () -> Unit) {
            main.post {
                if (session === this) {
                    try { action() } catch (e: RuntimeException) { fail(e.toString()) }
                }
            }
        }

        private val advertising = object : AdvertiseCallback() {
            override fun onStartFailure(errorCode: Int) = post { fail("BLE advertising failed ($errorCode)") }
        }

        fun open(manager: BluetoothManager): Boolean {
            server = manager.openGattServer(activity, this) ?: return false
            val service = BluetoothGattService(SERVICE, BluetoothGattService.SERVICE_TYPE_PRIMARY)
            service.addCharacteristic(BluetoothGattCharacteristic(RX,
                BluetoothGattCharacteristic.PROPERTY_WRITE or BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE,
                BluetoothGattCharacteristic.PERMISSION_WRITE))
            tx.addDescriptor(BluetoothGattDescriptor(CCCD,
                BluetoothGattDescriptor.PERMISSION_READ or BluetoothGattDescriptor.PERMISSION_WRITE))
            service.addCharacteristic(tx)
            return server?.addService(service) == true
        }

        override fun onServiceAdded(status: Int, service: BluetoothGattService) = post {
            if (status != BluetoothGatt.GATT_SUCCESS) {
                fail("BLE service registration failed ($status)")
                return@post
            }
            val settings = AdvertiseSettings.Builder().setConnectable(true)
                .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY).build()
            val data = AdvertiseData.Builder().addServiceUuid(ParcelUuid(SERVICE)).build()
            advertiser.startAdvertising(settings, data, advertising)
        }

        private fun disconnect() {
            queue.clear()
            busy = false
            if (peer != null) emit("disconnected")
            peer = null
        }

        fun close() {
            disconnect()
            runCatching { advertiser.stopAdvertising(advertising) }
            runCatching { server?.close() }
            server = null
        }

        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, newState: Int) = post {
            if (device == peer && newState == BluetoothProfile.STATE_DISCONNECTED) disconnect()
        }

        override fun onDescriptorReadRequest(device: BluetoothDevice, id: Int, offset: Int,
                                             descriptor: BluetoothGattDescriptor) = post {
            val value = if (peer == device) BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                        else BluetoothGattDescriptor.DISABLE_NOTIFICATION_VALUE
            if (offset in 0..value.size) {
                server?.sendResponse(device, id, BluetoothGatt.GATT_SUCCESS, offset, value.copyOfRange(offset, value.size))
            } else {
                server?.sendResponse(device, id, BluetoothGatt.GATT_INVALID_OFFSET, offset, null)
            }
        }

        override fun onDescriptorWriteRequest(device: BluetoothDevice, id: Int, descriptor: BluetoothGattDescriptor,
            prepared: Boolean, respond: Boolean, offset: Int, value: ByteArray?) = post {
            val bytes = value ?: ByteArray(0)
            val enable = bytes.contentEquals(BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
            val valid = descriptor.uuid == CCCD && !prepared && offset == 0 &&
                (peer == null || device == peer) &&
                (enable || bytes.contentEquals(BluetoothGattDescriptor.DISABLE_NOTIFICATION_VALUE))
            val status = if (valid) BluetoothGatt.GATT_SUCCESS else BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED
            if (respond && server?.sendResponse(device, id, status, 0, null) != true) return@post
            if (!valid) return@post
            if (!enable) disconnect()
            else if (peer == null) {
                peer = device
                emit("connected")
            }
        }

        override fun onCharacteristicWriteRequest(device: BluetoothDevice, id: Int,
            characteristic: BluetoothGattCharacteristic, prepared: Boolean, respond: Boolean,
            offset: Int, value: ByteArray?) = post {
            val bytes = value ?: ByteArray(0)
            val valid = device == peer && characteristic.uuid == RX && !prepared && offset == 0
            if (respond) server?.sendResponse(device, id,
                if (valid) BluetoothGatt.GATT_SUCCESS else BluetoothGatt.GATT_WRITE_NOT_PERMITTED, 0, null)
            if (valid && bytes.isNotEmpty()) sink?.success(mapOf("type" to "data", "bytes" to bytes))
        }

        private var retryCount = 0

        fun send(bytes: ByteArray): Boolean {
            if (peer == null || bytes.size > (52428 - queue.size) * 20) return false
            for (i in bytes.indices step 20) queue.addLast(bytes.copyOfRange(i, minOf(i + 20, bytes.size)))
            return flush()
        }

        @Suppress("DEPRECATION")
        private fun flush(): Boolean {
            val device = peer ?: return false
            val gatt = server ?: return false
            if (busy || queue.isEmpty()) return true
            val chunk = queue.first()
            try {
                val status = if (Build.VERSION.SDK_INT >= 33) {
                    gatt.notifyCharacteristicChanged(device, tx, false, chunk)
                } else {
                    tx.value = chunk
                    if (gatt.notifyCharacteristicChanged(device, tx, false)) BluetoothStatusCodes.SUCCESS
                    else BluetoothStatusCodes.ERROR_GATT_WRITE_REQUEST_BUSY
                }
                if (status == BluetoothStatusCodes.SUCCESS) {
                    busy = true
                    retryCount = 0
                    return true
                }
                if (status == BluetoothStatusCodes.ERROR_GATT_WRITE_REQUEST_BUSY && retryCount < 8) {
                    retryCount += 1
                    main.postDelayed({ if (session === this) flush() }, 25L)
                    return true
                }
                return fail("BLE notification rejected ($status)")
            } catch (e: RuntimeException) {
                return fail(e.toString())
            }
        }

        override fun onNotificationSent(device: BluetoothDevice, status: Int) = post {
            if (device != peer || !busy) return@post
            if (status != BluetoothGatt.GATT_SUCCESS) {
                fail("BLE notification failed ($status)")
                return@post
            }
            busy = false
            queue.removeFirst()
            flush()
        }
    }
}
