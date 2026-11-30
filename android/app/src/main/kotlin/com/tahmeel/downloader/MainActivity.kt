package com.tahmeel.downloader

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        YtdlpBridge.registerWith(
            flutterEngine.dartExecutor.binaryMessenger,
            applicationContext,
        )
    }
}
