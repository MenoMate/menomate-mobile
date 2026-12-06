package com.menomate.menomate_mobile

import android.content.ActivityNotFoundException
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // IANA timezone for user-local calendar semantics (Batch 2D-1).
        // TimeZone.getDefault().id is always an IANA/Olson identifier
        // on Android (e.g. "Asia/Kolkata"), never a bare offset.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "menomate/timezone",
        ).setMethodCallHandler { call, result ->
            if (call.method == "getLocalTimezone") {
                result.success(java.util.TimeZone.getDefault().id)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "menomate/report_share",
        ).setMethodCallHandler { call, result ->
            val text = call.arguments as? String
            if (call.method != "shareReport") {
                result.notImplemented()
            } else if (text.isNullOrBlank()) {
                result.error("empty_report", "The report is empty.", null)
            } else {
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, text)
                }
                try {
                    startActivity(Intent.createChooser(send, null))
                    result.success(null)
                } catch (_: ActivityNotFoundException) {
                    result.error("sharing_unavailable", "No sharing app is available.", null)
                }
            }
        }
    }
}
