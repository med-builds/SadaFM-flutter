package com.sadafm.mobile

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        DpopSignerHostApi.setUp(messenger, AndroidDpopSigner())
        RoomAudioHostApi.setUp(messenger, AndroidRoomAudioController(applicationContext))
        RoomAudioForegroundService.flutterApi = RoomAudioFlutterApi(messenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        RoomAudioForegroundService.flutterApi = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
