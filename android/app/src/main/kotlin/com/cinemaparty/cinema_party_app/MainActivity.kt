package com.cinemaparty.cinema_party_app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var torrentBridge: TorrentBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val bridge = TorrentBridge(applicationContext)
        torrentBridge = bridge

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.cinemaparty/torrent"
        ).setMethodCallHandler(bridge)

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.cinemaparty/torrent_events"
        ).setStreamHandler(bridge)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.cinemaparty/updater"
        ).setMethodCallHandler(AppUpdateBridge(applicationContext))
    }

    override fun onDestroy() {
        torrentBridge?.dispose()
        super.onDestroy()
    }
}
