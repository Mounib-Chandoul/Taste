package com.example.musiclab

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

// audio_service requires this base class so the background AudioService can
// share the same FlutterEngine. Extending plain FlutterActivity makes
// JustAudioBackground.init() fail, leaving its audioHandler uninitialized.
class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        SleepAlarmPlugin.register(flutterEngine, applicationContext)
    }
}
