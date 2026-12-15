package com.menomate.menomate_mobile

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

class MainActivity : FlutterActivity() {
    private val exportRequest = 24917
    private var pendingExport: Pair<String, MethodChannel.Result>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "menomate/wearable_session")
            .setMethodCallHandler { call, result ->
                val argument = call.arguments as? String
                when (call.method) {
                    "start" -> result.success(argument?.let { WearableSessionService.start(applicationContext, it) })
                    "active" -> result.success(argument != null && WearableSessionService.isActive(argument))
                    "stop" -> {
                        argument?.let { WearableSessionService.stop(applicationContext, it) }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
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
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "menomate/data_export",
        ).setMethodCallHandler { call, result ->
            if (call.method != "saveArchive") {
                result.notImplemented()
            } else {
                openExportPicker(call.arguments as? String, result)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun openExportPicker(archive: String?, result: MethodChannel.Result) {
        if (archive.isNullOrBlank() || pendingExport != null) {
            result.error("export_unavailable", "Could not start the export.", null)
            return
        }
        pendingExport = archive to result
        val picker = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/json"
            putExtra(Intent.EXTRA_TITLE, "MenoMate-data.json")
        }
        try {
            startActivityForResult(picker, exportRequest)
        } catch (_: ActivityNotFoundException) {
            pendingExport = null
            result.error("picker_unavailable", "No file picker is available.", null)
        }
    }

    @Deprecated("Uses Android's Storage Access Framework result.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != exportRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val (archive, result) = pendingExport ?: return
        pendingExport = null
        val destination = data?.data
        if (resultCode != Activity.RESULT_OK || destination == null) {
            result.success(false)
            return
        }
        Thread {
            try {
                val stream = contentResolver.openOutputStream(destination, "wt")
                    ?: throw IOException("Could not open the selected document.")
                stream.bufferedWriter(Charsets.UTF_8).use { it.write(archive) }
                runOnUiThread { result.success(true) }
            } catch (_: IOException) {
                runOnUiThread { result.error("export_failed", "Could not save the export.", null) }
            } catch (_: SecurityException) {
                runOnUiThread { result.error("export_failed", "Could not save the export.", null) }
            }
        }.start()
    }
}
