package com.kodjodevf.mangayomi

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.os.Build
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.FloatBuffer
import java.nio.IntBuffer
import java.util.concurrent.Executors

object PageOcrGlitch {
    private const val TAG = "GlitchOcr"
    private val executor = Executors.newSingleThreadExecutor()
    private var directory: String? = null
    private var npuDirectory = ""
    private val backends = LinkedHashMap<String, String>()
    private val backend get() = backends.entries.joinToString(" ") { "${it.key}=${it.value}" }
    private var sessions = HashMap<String, OrtSession>()
    private var htp = true
    private var units = "auto"
    private var decode = "auto"
    private val reports = ArrayList<String>()
    private var kv: OrtSession.Result? = null
    private var kCache: OnnxTensor? = null
    private var vCache: OnnxTensor? = null
    private var pagePath: String? = null
    private var page: Bitmap? = null
    private var loadedLibrary = false

    private fun supported(): Boolean = try {
        Build.VERSION.SDK_INT >= 30 && Build.SUPPORTED_ABIS.contains("arm64-v8a")
    } catch (e: Throwable) {
        false
    }

    fun attach(context: Context, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "glitch/page_ocr").setMethodCallHandler { call, result ->
            if (call.method == "supported") {
                result.success(supported())
                return@setMethodCallHandler
            }
            val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
            executor.execute {
                try {
                    val value = handle(call.method, args)
                    android.os.Handler(context.mainLooper).post { result.success(value) }
                } catch (e: Throwable) {
                    Log.w(TAG, "${call.method} failed", e)
                    android.os.Handler(context.mainLooper).post { result.error(call.method, e.toString(), null) }
                }
            }
        }
    }

    private fun handle(method: String, args: Map<*, *>): Any? = when (method) {
        "load" -> { load(args["dir"] as String, args["npu"] as String, args["htp"] as? Boolean ?: true, args["units"] as? String ?: "auto", args["decode"] as? String ?: "auto"); backend }
        "report" -> reports.toList()
        "detect" -> detect(args["source"] as String, args["width"] as Int, args["height"] as Int)
        "crops" -> crops(args["source"] as String, rects(args["rects"]), (args["sizes"] as List<*>).map { s -> (s as List<*>).map { (it as Number).toInt() } })
        "plain" -> plain(args["source"] as String, rects(args["rects"]))
        "prefill" -> prefill(args)
        "decode" -> decode(args)
        else -> throw IllegalArgumentException("unsupported")
    }

    private fun rects(value: Any?): List<DoubleArray> =
        (value as List<*>).map { r -> (r as List<*>).map { (it as Number).toDouble() }.toDoubleArray() }

    internal var prepack = true

    internal fun options(threads: Int): OrtSession.SessionOptions = OrtSession.SessionOptions().apply {
        setIntraOpNumThreads(threads)
        setOptimizationLevel(OrtSession.SessionOptions.OptLevel.BASIC_OPT)
        if (!prepack) addConfigEntry("session.disable_prepacking", "1")
    }

    private fun cpu(model: String): OrtSession = options(4).use { options ->
        OrtEnvironment.getEnvironment().createSession(model, options)
    }

    private fun qnn(npu: String, model: String, cache: File?): OrtSession = options(2).use { options ->
        if (cache != null) {
            options.addConfigEntry("ep.context_enable", "1")
            options.addConfigEntry("ep.context_embed_mode", "1")
            options.addConfigEntry("ep.context_file_path", cache.path)
        }
        options.addQnn(mapOf("backend_path" to "$npu/libQnnHtp.so", "enable_htp_fp16_precision" to "1", "htp_performance_mode" to "burst", "htp_graph_finalization_optimization_mode" to "3"))
        OrtEnvironment.getEnvironment().createSession(model, options)
    }

    private fun gpu(npu: String, model: String): OrtSession = options(2).use { options ->
        val env = OrtEnvironment.getEnvironment()
        options.addWebGPU(emptyMap())
        File(npu, "ocr-gpu-attempt").writeText(File(model).name)
        env.createSession(model, options)
    }

    internal fun order(units: String, accelerate: Boolean, gpu: Boolean): List<String> = when {
        !accelerate || units == "cpu" -> listOf("cpu")
        units == "gpu" || gpu -> listOf("gpu", "npu", "cpu")
        else -> listOf("npu", "cpu")
    }

    private fun probe(session: OrtSession) {
        val env = OrtEnvironment.getEnvironment()
        OnnxTensor.createTensor(env, FloatBuffer.allocate(3 * 1536 * 1088), longArrayOf(1, 3, 1536, 1088)).use { tensor ->
            session.run(mapOf("x" to tensor)).close()
        }
    }

    private fun open(name: String, npu: String, model: String, cache: File?, order: List<String>): OrtSession {
        val errors = StringBuilder()
        for (kind in order) {
            try {
                return when (kind) {
                    "npu" -> qnn(npu, model, cache).also { backends[name] = "qnn" }
                    "gpu" -> gpu(npu, model).also {
                        if (name == "det") try { probe(it) } catch (e: Throwable) { it.close(); throw e }
                        backends[name] = "webgpu"
                    }
                    else -> cpu(model).also { backends[name] = if (errors.isEmpty()) "cpu" else "cpu(${errors.toString().take(160)})" }
                }
            } catch (e: Throwable) {
                Log.w(TAG, "$kind session failed for $model", e)
                errors.append("$kind: $e\n")
            }
        }
        throw IllegalStateException(errors.toString())
    }

    internal fun load(dir: String, npu: String, htp: Boolean, units: String = "auto", decode: String = "auto") {
        if (directory == dir && this.htp == htp && this.units == units && this.decode == decode && sessions.size == 3) return
        sessions.values.forEach { it.close() }
        sessions.clear()
        reports.clear()
        directory = null
        try {
            if (!loadedLibrary) {
                System.load("$npu/libonnxruntime.so")
                loadedLibrary = true
            }
            npuDirectory = npu
            val crashed = File(npu, "ocr-gpu-attempt").takeIf { it.isFile }?.readText()
            if (crashed != null && units != "cpu") reports.add("gpu skipped: the app closed while $crashed ran on the GPU")
            for (name in listOf("det", "nova_prefill", "nova_decode")) {
                val started = System.nanoTime()
                val choice = if (name == "nova_decode" && decode != "auto") decode else units
                val order = order(choice, name == "det" || htp, (name != "nova_decode" || choice == "gpu") && crashed == null).filter { it != "npu" || File(npu, "libQnnHtp.so").isFile }
                val cache = File(npu, "cache/ocr-$name-${File("$dir/$name.onnx").length()}.onnx")
                cache.parentFile?.listFiles()?.forEach { if (it.name.startsWith("ocr-$name") && it != cache) it.delete() }
                var session = if (order.first() != "npu" || !cache.isFile) null else try {
                    open(name, npu, cache.path, null, listOf("npu"))
                } catch (e: Throwable) {
                    cache.delete()
                    null
                }
                if (session == null && order.first() == "npu") {
                    val part = File(cache.path + ".part")
                    try {
                        cache.parentFile?.mkdirs()
                        part.delete()
                        open(name, npu, "$dir/$name.onnx", part, listOf("npu")).close()
                        if (part.renameTo(cache)) session = open(name, npu, cache.path, null, listOf("npu"))
                    } catch (e: Throwable) {
                        Log.w(TAG, "context cache $name not written", e)
                        cache.delete()
                    } finally {
                        part.delete()
                    }
                }
                sessions[name] = session ?: open(name, npu, "$dir/$name.onnx", null, order)
                reports.add("session $name backend=${backends[name]} ${(System.nanoTime() - started) / 1000000} ms")
                Log.i(TAG, reports.last())
            }
        } catch (e: Throwable) {
            sessions.values.forEach { it.close() }
            sessions.clear()
            throw e
        }
        directory = dir
        this.htp = htp
        this.units = units
        this.decode = decode
    }

    private fun image(source: String, fresh: Boolean = false): Bitmap {
        page?.let { if (!fresh && pagePath == source) return it }
        page?.recycle()
        page = null
        pagePath = null
        val bitmap = BitmapFactory.decodeFile(source, BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.ARGB_8888 })
            ?: throw IllegalStateException("decode")
        page = bitmap
        pagePath = source
        return bitmap
    }

    private fun draw(image: Bitmap, rect: Rect?, width: Int, height: Int): IntArray {
        val target = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(target)
        canvas.drawColor(Color.WHITE)
        canvas.drawBitmap(image, rect ?: Rect(0, 0, image.width, image.height), Rect(0, 0, width, height), Paint(Paint.FILTER_BITMAP_FLAG))
        val pixels = IntArray(width * height)
        target.getPixels(pixels, 0, width, 0, 0, width, height)
        target.recycle()
        return pixels
    }

    internal fun detect(source: String, width: Int, height: Int): Map<String, Any> {
        val session = sessions["det"] ?: throw IllegalStateException("not_loaded")
        val image = image(source, fresh = true)
        val scale = minOf(width.toDouble() / image.width, height.toDouble() / image.height)
        val rw = maxOf(32, (image.width * scale).toInt() / 32 * 32)
        val rh = maxOf(32, (image.height * scale).toInt() / 32 * 32)
        val pixels = draw(image, null, rw, rh)
        val plane = width * height
        val input = FloatArray(3 * plane) { 1f }
        for (y in 0 until rh) for (x in 0 until rw) {
            val p = pixels[y * rw + x]
            input[y * width + x] = ((p shr 16 and 255) / 255f - 0.5f) / 0.5f
            input[plane + y * width + x] = ((p shr 8 and 255) / 255f - 0.5f) / 0.5f
            input[2 * plane + y * width + x] = ((p and 255) / 255f - 0.5f) / 0.5f
        }
        val env = OrtEnvironment.getEnvironment()
        OnnxTensor.createTensor(env, FloatBuffer.wrap(input), longArrayOf(1, 3, height.toLong(), width.toLong())).use { tensor ->
            session.run(mapOf("x" to tensor)).use { result ->
                val prob = (result[0] as OnnxTensor).floatBuffer
                val out = FloatArray(rw * rh)
                for (y in 0 until rh) for (x in 0 until rw) out[y * rw + x] = prob.get(y * width + x)
                return mapOf("width" to image.width, "height" to image.height, "rw" to rw, "rh" to rh, "prob" to out)
            }
        }
    }

    private fun crops(source: String, rects: List<DoubleArray>, sizes: List<List<Int>>): List<ByteArray> {
        val image = image(source)
        return rects.zip(sizes).map { (r, size) ->
            val pixels = draw(image, Rect(r[0].toInt(), r[1].toInt(), r[2].toInt(), r[3].toInt()), size[0], size[1])
            val rgb = ByteArray(pixels.size * 3)
            for (i in pixels.indices) {
                rgb[i * 3] = (pixels[i] shr 16 and 255).toByte()
                rgb[i * 3 + 1] = (pixels[i] shr 8 and 255).toByte()
                rgb[i * 3 + 2] = (pixels[i] and 255).toByte()
            }
            rgb
        }
    }

    private fun plain(source: String, rects: List<DoubleArray>): List<Boolean> {
        val image = image(source)
        return rects.map { r ->
            val w = maxOf(1, (r[2] - r[0]).toInt())
            val h = maxOf(1, (r[3] - r[1]).toInt())
            val pixels = draw(image, Rect(r[0].toInt(), r[1].toInt(), r[0].toInt() + w, r[1].toInt() + h), w, h)
            var bright = 0
            for (p in pixels) {
                val luma = ((p shr 16 and 255) * 299 + (p shr 8 and 255) * 587 + (p and 255) * 114) / 1000
                if (luma >= 240) bright++
            }
            bright * 4 >= w * h * 3
        }
    }

    private fun floats(args: Map<*, *>, name: String, shape: LongArray): OnnxTensor {
        val values = args[name] as? FloatArray ?: throw IllegalArgumentException("args $name")
        return OnnxTensor.createTensor(OrtEnvironment.getEnvironment(), FloatBuffer.wrap(values), shape)
    }

    private fun ints(values: IntArray, shape: LongArray): OnnxTensor =
        OnnxTensor.createTensor(OrtEnvironment.getEnvironment(), IntBuffer.wrap(values), shape)

    private fun argmax(result: OrtSession.Result): Int {
        val logits = (result[0] as OnnxTensor).floatBuffer
        var best = 0
        var bestValue = Float.NEGATIVE_INFINITY
        for (i in 0 until logits.limit()) {
            val v = logits.get(i)
            if (v > bestValue) { bestValue = v; best = i }
        }
        return best
    }

    private fun keep(result: OrtSession.Result, k: String, v: String) {
        kv?.close()
        kv = result
        kCache = result[k].get() as OnnxTensor
        vCache = result[v].get() as OnnxTensor
    }

    internal fun prefill(args: Map<*, *>): Int {
        val session = sessions["nova_prefill"] ?: throw IllegalStateException("not_loaded")
        val n = 256L
        val l = 128L
        val inputs = mapOf(
            "pixel_values" to floats(args, "pixel_values", longArrayOf(1, n, 768)),
            "pos_embeds" to floats(args, "pos_embeds", longArrayOf(1, n, 768)),
            "bos_ids" to ints(intArrayOf(args["bos"] as Int), longArrayOf(1, 1)),
            "vis_attn_mask" to floats(args, "vis_attn_mask", longArrayOf(1, 1, 1, n)),
            "unshuffle_idx" to ints(args["unshuffle_idx"] as IntArray, longArrayOf(1, l * 4)),
            "dw_idx9" to ints(args["dw_idx9"] as IntArray, longArrayOf(1, l * 9)),
            "cf_mask" to floats(args, "cf_mask", longArrayOf(1, 8, l, l)),
            "dec_vis_mask" to floats(args, "dec_vis_mask", longArrayOf(1, 1, 1, l)),
            "bos_mask" to floats(args, "bos_mask", longArrayOf(1, 1, 1, l + 1)),
            "cos_vis" to floats(args, "cos_vis", longArrayOf(1, l, 32)),
            "sin_vis" to floats(args, "sin_vis", longArrayOf(1, l, 32)),
        )
        try {
            val result = session.run(inputs)
            keep(result, "k_cache", "v_cache")
            File(npuDirectory, "ocr-gpu-attempt").delete()
            return argmax(result)
        } finally {
            inputs.values.forEach { it.close() }
        }
    }

    internal fun decode(args: Map<*, *>): Int {
        val session = sessions["nova_decode"] ?: throw IllegalStateException("not_loaded")
        val k = kCache ?: throw IllegalStateException("not_loaded")
        val v = vCache ?: throw IllegalStateException("not_loaded")
        val c = 256
        val mask = args["mask"] as FloatArray
        val slotIndex = args["slot"] as Int
        val bias = FloatArray(c) { if (mask[it] > 0) 0f else -10000f }
        val slot = FloatArray(c) { if (it == slotIndex) 1f else 0f }
        val env = OrtEnvironment.getEnvironment()
        val inputs = mapOf(
            "input_ids" to ints(intArrayOf(args["token"] as Int), longArrayOf(1, 1)),
            "cos_step" to floats(args, "cos", longArrayOf(1, 1, 32)),
            "sin_step" to floats(args, "sin", longArrayOf(1, 1, 32)),
            "attn_bias" to OnnxTensor.createTensor(env, FloatBuffer.wrap(bias), longArrayOf(1, 1, 1, c.toLong())),
            "slot" to OnnxTensor.createTensor(env, FloatBuffer.wrap(slot), longArrayOf(1, 1, c.toLong(), 1)),
            "k_cache" to k,
            "v_cache" to v,
        )
        try {
            val result = session.run(inputs)
            keep(result, "k_cache_out", "v_cache_out")
            return argmax(result)
        } finally {
            inputs.filterKeys { it != "k_cache" && it != "v_cache" }.values.forEach { it.close() }
        }
    }
}
