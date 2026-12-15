package com.moneytracker.money_tracker

import android.Manifest
import android.content.ContentResolver
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hosts the "money_tracker/sms" channel used by the bank-SMS auto-sync:
 *  - hasPermission / requestPermission for READ_SMS
 *  - inbox(since, limit): SMS received after `since` (ms), newest first.
 * Messages are only read on the phone and only bank alerts are kept (in Dart).
 */
class MainActivity : FlutterFragmentActivity() {
    private val requestCode = 4711
    private var pendingPermission: MethodChannel.Result? = null

    // ---------------------------------------------------------------- share
    // "Share to Penny": bank SMS text or a statement file sent from another
    // app through Android's share sheet. Nothing is read unless you share it,
    // so no SMS or storage permission is needed.
    private var shareChannel: MethodChannel? = null
    private var pendingShare: Map<String, Any?>? = null
    private var dartReady = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) captureShare(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureShare(intent)
    }

    private fun captureShare(intent: Intent?) {
        val action = intent?.action ?: return
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.take(500_000)
        val uris = ArrayList<Uri>()
        if (action == Intent.ACTION_SEND) {
            streamExtra(intent)?.let { uris.add(it) }
        } else {
            streamListExtra(intent)?.let { uris.addAll(it) }
        }
        // Clear it so a rotation or relaunch doesn't import the same share twice.
        intent.action = Intent.ACTION_MAIN
        Thread {
            val files = ArrayList<Map<String, Any>>()
            var error: String? = null
            for (uri in uris.take(MAX_FILES)) {
                // Only content:// from the sharing app. file:// could point at
                // Penny's own private files, so it is refused.
                if (uri.scheme != ContentResolver.SCHEME_CONTENT || uri.authority == "$packageName.provider") {
                    error = "That file can't be opened. Save it to Downloads and use Choose file."
                    continue
                }
                try {
                    val name = displayName(uri) ?: "shared"
                    val bytes = contentResolver.openInputStream(uri)?.use { input ->
                        val buf = java.io.ByteArrayOutputStream()
                        val chunk = ByteArray(64 * 1024)
                        var total = 0
                        while (true) {
                            val n = input.read(chunk)
                            if (n < 0) break
                            total += n
                            if (total > MAX_BYTES) throw IllegalStateException("too big")
                            buf.write(chunk, 0, n)
                        }
                        buf.toByteArray()
                    }
                    if (bytes != null) files.add(mapOf("name" to name, "bytes" to bytes))
                } catch (e: IllegalStateException) {
                    error = "That file is too big to be a statement (limit 10 MB)."
                } catch (e: Exception) {
                    error = "That file couldn't be read."
                }
            }
            val payload = mapOf("text" to text, "files" to files, "error" to error)
            android.util.Log.i("Penny", "share received: ${files.size} file(s), text=${text != null}, error=${error != null}")
            runOnUiThread {
                val ch = shareChannel
                if (ch != null && dartReady) ch.invokeMethod("shared", payload) else pendingShare = payload
            }
        }.start()
    }

    @Suppress("DEPRECATION")
    private fun streamExtra(i: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) i.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else i.getParcelableExtra(Intent.EXTRA_STREAM)

    @Suppress("DEPRECATION")
    private fun streamListExtra(i: Intent): List<Uri>? =
        if (Build.VERSION.SDK_INT >= 33) i.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else i.getParcelableArrayListExtra(Intent.EXTRA_STREAM)

    private fun displayName(uri: Uri): String? =
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) c.getString(0)?.substringAfterLast('/')?.take(200) else null
        }

    private var ai: OnDeviceAiPlugin? = null

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        ai?.dispose()
        ai = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ai = OnDeviceAiPlugin(flutterEngine.dartExecutor.binaryMessenger)
        // Screenshot / recent-apps blocking, switchable in Privacy & security.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "money_tracker/security").setMethodCallHandler { call, result ->
            if (call.method == "setSecure") {
                if (call.argument<Boolean>("secure") == true) {
                    window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "money_tracker/share").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    // Dart asks once it is ready; returns a share that arrived before that.
                    "takePending" -> {
                        dartReady = true
                        result.success(pendingShare)
                        pendingShare = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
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

    companion object {
        private const val MAX_FILES = 5
        private const val MAX_BYTES = 10 * 1024 * 1024
    }
}
