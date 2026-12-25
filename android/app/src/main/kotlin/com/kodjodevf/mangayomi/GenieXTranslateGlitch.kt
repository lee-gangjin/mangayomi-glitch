package com.kodjodevf.mangayomi

import android.content.Context
import android.os.Build
import android.util.Log
import com.qualcomm.qti.geniex.GenieXSdk
import com.qualcomm.qti.geniex.LlmCreateInput
import com.qualcomm.qti.geniex.LlmWrapper
import com.qualcomm.qti.geniex.ModelConfig
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File

object GenieXTranslateGlitch {
    private const val TAG = "GlitchGenieX"
    private const val CHANNEL = "glitch/geniex_translate"
    private const val DEFAULT_CONTEXT_LEN = 2048
    private const val DEFAULT_MAX_TOKENS = 192

    private val lock = Any()
    private var sdkInitialized = false
    private var wrapper: LlmWrapper? = null
    private var loadedModelPath: String? = null
    private var loadedRuntimeId: String? = null

    fun attach(context: Context, engine: FlutterEngine) {
        val appContext = context.applicationContext
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(
            messenger,
            CHANNEL,
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "supported" -> result.success(isSupported())
                    "getStatus" -> synchronized(lock) {
                        result.success(
                            mapOf(
                                "supported" to isSupported(),
                                "loaded" to (wrapper != null),
                                "modelPath" to loadedModelPath,
                                "runtimeId" to loadedRuntimeId,
                            ),
                        )
                    }
                    "loadModel" -> {
                        val modelPath = call.argument<String>("modelPath")
                        val runtimeId = call.argument<String>("runtimeId") ?: "llama_cpp"
                        val contextLen = call.argument<Int>("contextLen") ?: DEFAULT_CONTEXT_LEN
                        if (modelPath.isNullOrBlank()) {
                            result.error("args", "Missing modelPath", null)
                            return@setMethodCallHandler
                        }
                        loadModel(appContext, modelPath, runtimeId, contextLen)
                        result.success(true)
                    }
                    "translate" -> {
                        val texts = call.argument<List<String>>("texts")
                        val mode = call.argument<String>("mode") ?: "webtoon"
                        val systemPrompt = call.argument<String>("systemPrompt") ?: ""
                        val stopTokens = call.argument<List<String>>("stopTokens")
                            ?: listOf("<|im_end|>", "<|endoftext|>")
                        val maxNewTokens = call.argument<Int>("maxNewTokens") ?: DEFAULT_MAX_TOKENS
                        val temperature = call.argument<Double>("temperature") ?: 0.0
                        if (texts == null) {
                            result.error("args", "Missing texts", null)
                            return@setMethodCallHandler
                        }
                        result.success(
                            translateBatch(
                                texts = texts,
                                mode = mode,
                                systemPrompt = systemPrompt,
                                stopTokens = stopTokens,
                                maxNewTokens = maxNewTokens,
                                temperature = temperature,
                            ),
                        )
                    }
                    "unloadModel" -> {
                        unload()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Throwable) {
                Log.e(TAG, "GenieX call ${call.method} failed", e)
                result.error("geniex", e.message ?: e.javaClass.simpleName, null)
            }
        }
    }

    private fun isSupported(): Boolean =
        Build.SUPPORTED_ABIS.any { it == "arm64-v8a" }

    private fun loadModel(
        context: Context,
        modelPath: String,
        runtimeId: String,
        contextLen: Int,
    ) {
        if (!isSupported()) {
            throw IllegalStateException("GenieX requires arm64-v8a")
        }
        val file = File(modelPath)
        if (!file.exists()) {
            throw IllegalArgumentException("Model not found: $modelPath")
        }
        synchronized(lock) {
            if (wrapper != null && loadedModelPath == modelPath && loadedRuntimeId == runtimeId) {
                return
            }
            unloadLocked()
            if (!sdkInitialized) {
                GenieXSdk.getInstance().init(context)
                sdkInitialized = true
            }
            val input = LlmCreateInput(
                model_path = modelPath,
                config = ModelConfig(nCtx = contextLen),
                runtime_id = runtimeId,
            )
            wrapper = LlmWrapper.builder()
                .setCreateInput(input)
                .build()
            loadedModelPath = modelPath
            loadedRuntimeId = runtimeId
            Log.i(TAG, "Loaded GenieX model runtime=$runtimeId path=$modelPath ctx=$contextLen")
        }
    }

    private fun translateBatch(
        texts: List<String>,
        mode: String,
        systemPrompt: String,
        stopTokens: List<String>,
        maxNewTokens: Int,
        temperature: Double,
    ): List<String> = synchronized(lock) {
        val llm = wrapper ?: throw IllegalStateException("GenieX model is not loaded")
        val header = if (mode == "novel") "[Novel EN->KO]" else "[Webtoon EN->KO]"
        texts.map { raw ->
            if (raw.isBlank()) {
                raw
            } else {
                val prompt = buildString {
                    append("<|im_start|>system\n")
                    append(systemPrompt)
                    append("<|im_end|>\n")
                    append("<|im_start|>user\n")
                    append(header)
                    append('\n')
                    append(raw.trim())
                    append("<|im_end|>\n")
                    append("<|im_start|>assistant\n")
                }
                val output = generateSingle(llm, prompt, stopTokens, maxNewTokens, temperature)
                cleanOutput(output, stopTokens)
            }
        }
    }

    private fun generateSingle(
        llm: LlmWrapper,
        prompt: String,
        stopTokens: List<String>,
        maxNewTokens: Int,
        temperature: Double,
    ): String {
        val response = llm.generate(prompt)
        return response?.toString() ?: ""
    }

    private fun cleanOutput(text: String, stopTokens: List<String>): String {
        var result = text
        for (token in stopTokens) {
            val idx = result.indexOf(token)
            if (idx >= 0) result = result.substring(0, idx)
        }
        return result
            .replace("<|im_end|>", "")
            .replace("<|endoftext|>", "")
            .trim()
    }

    fun unload() {
        synchronized(lock) {
            unloadLocked()
        }
    }

    private fun unloadLocked() {
        try {
            wrapper?.close()
        } catch (e: Throwable) {
            Log.w(TAG, "Error closing LlmWrapper", e)
        } finally {
            wrapper = null
            loadedModelPath = null
            loadedRuntimeId = null
        }
    }
}
