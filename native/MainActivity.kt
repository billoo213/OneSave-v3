package com.onesave.onesave

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    private fun take(i: Intent?): String? {
        if (i?.action != Intent.ACTION_SEND) return null
        // Ignore l'intention rejouée depuis l'historique des applications
        if (i.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        val text = i.getStringExtra(Intent.EXTRA_TEXT)
        i.removeExtra(Intent.EXTRA_TEXT)
        return text
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val video = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "onesave/ytdlp")
        val engine = Ytdlp(applicationContext, video)
        video.setMethodCallHandler(engine::handle)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "onesave/share")
        channel?.setMethodCallHandler { call, result ->
            if (call.method == "initial") result.success(take(intent)) else result.notImplemented()
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        take(intent)?.let { channel?.invokeMethod("shared", it) }
    }
}
