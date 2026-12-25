package com.kral.lazydeck

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var discovery: LanDiscovery? = null
    private var ble: BleChannelHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        discovery = LanDiscovery(this, flutterEngine.dartExecutor.binaryMessenger)
        ble = BleChannelHandler(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        discovery?.dispose()
        discovery = null
        ble?.dispose()
        ble = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == BleChannelHandler.PERMISSION_CODE) ble?.permissionResult()
    }
}
