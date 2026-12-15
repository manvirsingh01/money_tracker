package com.moneytracker.money_tracker

import android.os.Build
import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.GenerativeModel
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.generateContentRequest
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeout

/**
 * Ask Penny's on-device model: Gemini Nano through Android AICore (ML Kit
 * GenAI Prompt API). Inference runs on the phone; prompts never leave it.
 * Phones without AICore (or below Android 8) report "unavailable" and the
 * app uses its rule-based mode instead.
 *
 * Channel "money_tracker/ondevice_ai":
 *  - status   -> {engine, state: available|downloadable|downloading|unavailable}
 *  - prepare  -> starts the one-time model download (managed by the OS) / warms up
 *  - generate {system, prompt, temperature, maxTokens} -> String
 */
class OnDeviceAiPlugin(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val channel = MethodChannel(messenger, "money_tracker/ondevice_ai")
    private val lock = Mutex()
    private var downloadJob: Job? = null
    private var model: GenerativeModel? = null

    init {
        channel.setMethodCallHandler(this)
    }

    private fun client(): GenerativeModel? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        return model ?: try {
            Generation.getClient().also { model = it }
        } catch (e: Throwable) {
            null
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val m = client()
        if (m == null) {
            when (call.method) {
                "status" -> result.success(mapOf("engine" to "none", "state" to "unavailable", "reason" to "not supported"))
                "prepare" -> result.success(null)
                else -> result.error("AI_UNAVAILABLE", "No on-device model", null)
            }
            return
        }
        scope.launch {
            try {
                when (call.method) {
                    "status" -> {
                        val state = when (withTimeout(5_000) { m.checkStatus() }) {
                            FeatureStatus.AVAILABLE -> "available"
                            FeatureStatus.DOWNLOADABLE -> "downloadable"
                            FeatureStatus.DOWNLOADING -> "downloading"
                            else -> "unavailable"
                        }
                        result.success(
                            mapOf(
                                "engine" to if (state == "unavailable") "none" else "gemini-nano",
                                "state" to state,
                            )
                        )
                    }
                    "prepare" -> {
                        result.success(null)
                        when (m.checkStatus()) {
                            FeatureStatus.DOWNLOADABLE -> if (downloadJob?.isActive != true) {
                                downloadJob = scope.launch {
                                    try {
                                        m.download().collect { st ->
                                            if (st is DownloadStatus.DownloadCompleted) {
                                                try { m.warmup() } catch (_: Throwable) {}
                                            }
                                        }
                                    } catch (_: Throwable) {
                                        // Stays in basic mode; the next open tries again.
                                    }
                                }
                            }
                            FeatureStatus.AVAILABLE -> try { m.warmup() } catch (_: Throwable) {}
                            else -> {}
                        }
                    }
                    "generate" -> {
                        val system = call.argument<String>("system") ?: ""
                        val prompt = (call.argument<String>("prompt") ?: "").take(6_000)
                        val temp = (call.argument<Double>("temperature") ?: 0.2).toFloat()
                        val maxTokens = (call.argument<Int>("maxTokens") ?: 256).coerceIn(16, 512)
                        val text = lock.withLock {
                            withTimeout(20_000) {
                                val req = generateContentRequest(TextPart("$system\n\n$prompt")) {
                                    temperature = temp
                                    topK = 10
                                    maxOutputTokens = maxTokens
                                }
                                m.generateContent(req).candidates.firstOrNull()?.text ?: ""
                            }
                        }
                        result.success(text)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Throwable) {
                result.error("AI_ERROR", e.javaClass.simpleName, null)
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        scope.cancel()
        try { model?.close() } catch (_: Throwable) {}
        model = null
    }
}
