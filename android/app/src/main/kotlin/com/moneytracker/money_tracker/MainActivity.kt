package com.moneytracker.money_tracker

import android.Manifest
import android.content.pm.PackageManager
import android.net.Uri
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hosts the "money_tracker/sms" channel used by the bank-SMS auto-sync:
 *  - hasPermission / requestPermission for READ_SMS
 *  - inbox(since, limit): SMS received after `since` (ms), newest first.
 * Messages are only read on the phone and only bank alerts are kept (in Dart).
 */
class MainActivity : FlutterActivity() {
    private val requestCode = 4711
    private var pendingPermission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "money_tracker/sms").setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(hasSmsPermission())
                "requestPermission" -> {
                    if (hasSmsPermission()) {
                        result.success(true)
                    } else {
                        pendingPermission?.success(false)
                        pendingPermission = result
                        ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.READ_SMS), requestCode)
                    }
                }
                "inbox" -> {
                    if (!hasSmsPermission()) {
                        result.error("NO_PERMISSION", "SMS permission not granted", null)
                    } else {
                        val since = (call.argument<Number>("since") ?: 0).toLong()
                        val limit = (call.argument<Number>("limit") ?: 2000).toInt()
                        Thread {
                            try {
                                val out = readInbox(since, limit)
                                runOnUiThread { result.success(out) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("READ_FAILED", e.message, null) }
                            }
                        }.start()
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun hasSmsPermission() =
        ContextCompat.checkSelfPermission(this, Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED

    private fun readInbox(since: Long, limit: Int): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        contentResolver.query(
            Uri.parse("content://sms/inbox"),
            arrayOf("address", "body", "date"),
            "date > ?",
            arrayOf(since.toString()),
            "date DESC",
        )?.use { c ->
            val a = c.getColumnIndexOrThrow("address")
            val b = c.getColumnIndexOrThrow("body")
            val d = c.getColumnIndexOrThrow("date")
            while (c.moveToNext() && out.size < limit) {
                out.add(mapOf("address" to (c.getString(a) ?: ""), "body" to (c.getString(b) ?: ""), "date" to c.getLong(d)))
            }
        }
        return out
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grantResults)
        if (code == requestCode) {
            pendingPermission?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            pendingPermission = null
        }
    }
}
