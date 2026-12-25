package com.kodjodevf.mangayomi

import android.content.Context
import android.os.Build
import android.util.Log
import com.geniex.sdk.GenieXSdk
import com.geniex.sdk.LlmWrapper
import com.geniex.sdk.bean.GenerationConfig
import com.geniex.sdk.bean.LlmCreateInput
import com.geniex.sdk.bean.LlmStreamResult
import com.geniex.sdk.bean.ModelConfig
import com.geniex.sdk.bean.SamplerConfig
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import kotlinx.coroutines.runBlocking
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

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
    private var loadedContextLen: Int = 0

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

    private fun initSdkLocked(context: Context) {
        if (sdkInitialized) return
        val latch = CountDownLatch(1)
        var initError: String? = null
        GenieXSdk.getInstance().init(
            context,
            object : GenieXSdk.InitCallback {
                override fun onSuccess() {
                    latch.countDown()
                }

                override fun onFailure(error: String) {
                    initError = error
                    latch.countDown()
                }
            },
        )
        if (!latch.await(30, TimeUnit.SECONDS)) {
            throw IllegalStateException("GenieXSdk init timed out")
        }
        if (initError != null) {
            throw IllegalStateException("GenieXSdk init failed: $initError")
        }
        sdkInitialized = true
    }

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
            if (wrapper != null &&
                loadedModelPath == modelPath &&
                loadedRuntimeId == runtimeId &&
                loadedContextLen == contextLen
            ) {
                return
            }
            unloadLocked()
            initSdkLocked(context)
            val input = LlmCreateInput(
                model_path = modelPath,
                config = ModelConfig(nCtx = contextLen),
                runtime_id = runtimeId,
            )
            wrapper = runBlocking {
                LlmWrapper.builder()
                    .llmCreateInput(input)
                    .build()
                    .getOrThrow()
            }
            loadedModelPath = modelPath
            loadedRuntimeId = runtimeId
            loadedContextLen = contextLen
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
        val stopArray = stopTokens.toTypedArray()
        val config = GenerationConfig(
            maxTokens = maxNewTokens,
            stopWords = stopArray,
            stopCount = stopArray.size,
            samplerConfig = SamplerConfig(temperature = temperature.toFloat()),
        )
        runBlocking {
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
                    val output = StringBuilder()
                    var failed: Throwable? = null
                    llm.generateStreamFlow(
                        prompt,
                        generationConfig = config,
                    ).collect { event ->
                        when (event) {
                            is LlmStreamResult.Token -> output.append(event.text)
                            is LlmStreamResult.Error -> failed = event.throwable
                            is LlmStreamResult.Completed -> Unit
                        }
                    }
                    try {
                        llm.reset()
                    } catch (e: Throwable) {
                        Log.w(TAG, "GenieX reset failed; reloading wrapper on next call", e)
                        unloadLocked()
                        throw e
                    }
                    if (failed != null) throw failed!!
                    cleanOutput(output.toString(), stopTokens)
                }
            }
        }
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
            loadedContextLen = 0
        }
    }
}
