package com.kral.lazydeck

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

// Android versions before API 34 allow only one concurrent resolution.
@Suppress("DEPRECATION")
class LanDiscovery(context: Context, messenger: BinaryMessenger) : EventChannel.StreamHandler {
    private val channel = EventChannel(messenger, "com.kral.lazydeck/discovery")
    private val manager = context.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val main = Handler(Looper.getMainLooper())
    private var scan: Scan? = null
    init { channel.setStreamHandler(this) }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        onCancel(null)
        val next = Scan(events)
        scan = next
        try { manager.discoverServices("_lazydeck._tcp.", NsdManager.PROTOCOL_DNS_SD, next) }
        catch (_: RuntimeException) { next.fail() }
    }

    override fun onCancel(arguments: Any?) {
        val previous = scan ?: return
        scan = null
        runCatching { manager.stopServiceDiscovery(previous) }
    }

    fun dispose() {
        onCancel(null)
        channel.setStreamHandler(null)
    }

    private inner class Scan(val sink: EventChannel.EventSink) : NsdManager.DiscoveryListener {
        val pending = linkedMapOf<String, NsdServiceInfo>()
        var resolving = false
        fun fail() { main.post { if (scan === this) sink.error("nsd", "局域网发现不可用", null) } }
        override fun onDiscoveryStarted(type: String) {}
        override fun onDiscoveryStopped(type: String) {}
        override fun onStartDiscoveryFailed(type: String, code: Int) = fail()
        override fun onStopDiscoveryFailed(type: String, code: Int) {}
        override fun onServiceLost(info: NsdServiceInfo) {
            main.post { pending.remove(info.serviceName) }
        }
        override fun onServiceFound(info: NsdServiceInfo) {
            main.post {
                if (scan === this && pending.size < 32 && !info.serviceName.startsWith("LazyDeck-AWDL-", true)) {
                    pending[info.serviceName] = info
                    resolveNext()
                }
            }
        }
        fun resolveNext() {
            if (scan !== this || resolving) return
            val item = pending.remove(pending.keys.firstOrNull() ?: return) ?: return
            resolving = true
            val listener = object : NsdManager.ResolveListener {
                override fun onResolveFailed(info: NsdServiceInfo, code: Int) = complete(null)
                override fun onServiceResolved(info: NsdServiceInfo) = complete(info)
                fun complete(info: NsdServiceInfo?) {
                    main.post {
                        if (scan !== this@Scan) return@post
                        resolving = false
                        info?.host?.hostAddress?.let { sink.success(listOf(it, info.port)) }
                        resolveNext()
                    }
                }
            }
            try { manager.resolveService(item, listener) }
            catch (_: RuntimeException) { listener.complete(null) }
        }
    }
}
