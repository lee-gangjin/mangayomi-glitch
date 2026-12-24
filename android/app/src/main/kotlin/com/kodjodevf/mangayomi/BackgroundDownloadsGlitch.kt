package com.kodjodevf.mangayomi

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

object BackgroundDownloadsGlitch {
    const val OPEN = "com.kodjodevf.mangayomi.glitch.DOWNLOADS"
    const val STOP = "com.kodjodevf.mangayomi.glitch.STOP_DOWNLOADS"
    private var engine: FlutterEngine? = null
    private var activity = WeakReference<FlutterFragmentActivity>(null)
    private var channel: MethodChannel? = null
    private var hasWork = false
    private val handler = Handler(Looper.getMainLooper())
    val retainedEngine: FlutterEngine? get() = engine.takeIf { hasWork }

    fun attach(host: FlutterFragmentActivity, value: FlutterEngine) {
        activity = WeakReference(host)
        if (engine !== value) release()
        engine = value
        val context = host.applicationContext
        channel = MethodChannel(value.dartExecutor.binaryMessenger,
            "com.kodjodevf.mangayomi.glitch/downloads").also { bridge ->
            bridge.setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> try {
                        val notice = DownloadNoticeGlitch.from(call)
                        if (!DownloadServiceGlitch.update(notice)) {
                            ContextCompat.startForegroundService(context,
                                Intent(context, DownloadServiceGlitch::class.java).putExtras(notice.toBundle()))
                        }
                        hasWork = true
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("service_unavailable", error.javaClass.simpleName, null)
                    }
                    "stop" -> {
                        hasWork = false
                        DownloadServiceGlitch.retire()
                        context.stopService(Intent(context, DownloadServiceGlitch::class.java))
                        result.success(null)
                        releaseIfDetached()
                    }
                    else -> result.notImplemented()
                }
            }
        }
        if (host.intent?.action == OPEN) open(host.intent)
    }

    fun open(intent: Intent) {
        if (intent.action != OPEN) return
        intent.action = Intent.ACTION_MAIN
        channel?.invokeMethod("open", null)
    }

    fun detach(host: FlutterFragmentActivity) {
        if (activity.get() !== host) return
        activity.clear()
        releaseIfDetached()
    }

    fun stopFromNotification() { channel?.invokeMethod("stop", null) }
    fun timedOut() {
        hasWork = false
        channel?.invokeMethod("timeout", null)
    }
    fun serviceStopped() { if (hasWork) unavailable() }
    fun unavailable() {
        hasWork = false
        channel?.invokeMethod("unavailable", null)
        releaseIfDetached()
    }

    private fun releaseIfDetached() {
        handler.post { if (!hasWork && activity.get() == null) release() }
    }

    private fun release() {
        val old = engine ?: return
        val bridge = channel
        engine = null
        channel = null
        bridge?.setMethodCallHandler(null)
        var destroyed = false
        val destroy = Runnable {
            if (!destroyed) {
                destroyed = true
                old.destroy()
            }
        }
        handler.postDelayed(destroy, 3_000)
        bridge?.invokeMethod("release", null, object : MethodChannel.Result {
            override fun success(result: Any?) { handler.post(destroy) }
            override fun error(code: String, message: String?, details: Any?) { handler.post(destroy) }
            override fun notImplemented() { handler.post(destroy) }
        })
    }
}

class RetainedFlutterFragmentGlitch : FlutterFragment() {
    override fun shouldDestroyEngineWithHost() = false
}

data class DownloadNoticeGlitch(
    val series: String,
    val chapter: String,
    val percent: Int,
    val total: Int,
    val completed: Int,
    val failed: Int,
    val current: Int,
    val overallPercent: Int,
    val ko: Boolean,
) {
    val preparing get() = percent < 0

    fun toBundle() = Bundle().apply {
        putString("series", series)
        putString("chapter", chapter)
        putInt("percent", percent)
        putInt("total", total)
        putInt("completed", completed)
        putInt("failed", failed)
        putInt("current", current)
        putInt("overallPercent", overallPercent)
        putBoolean("ko", ko)
    }

    companion object {
        fun from(call: MethodCall) = normalize(
            series = call.argument<String>("series") ?: call.argument<String>("title") ?: "",
            chapter = call.argument<String>("chapter") ?: "",
            percent = call.argument<Int>("percent") ?: -1,
            total = call.argument<Int>("total") ?: 1,
            completed = call.argument<Int>("completed") ?: 0,
            failed = call.argument<Int>("failed") ?: 0,
            current = call.argument<Int>("current") ?: 1,
            overallPercent = call.argument<Int>("overallPercent") ?: 0,
            ko = call.argument<Boolean>("ko") ?: false)

        fun from(bundle: Bundle) = normalize(
            series = bundle.getString("series") ?: "",
            chapter = bundle.getString("chapter") ?: "",
            percent = bundle.getInt("percent", -1),
            total = bundle.getInt("total", 1),
            completed = bundle.getInt("completed", 0),
            failed = bundle.getInt("failed", 0),
            current = bundle.getInt("current", 1),
            overallPercent = bundle.getInt("overallPercent", 0),
            ko = bundle.getBoolean("ko", false))

        private fun normalize(series: String, chapter: String, percent: Int, total: Int, completed: Int,
            failed: Int, current: Int, overallPercent: Int, ko: Boolean): DownloadNoticeGlitch {
            val size = total.coerceAtLeast(1)
            return DownloadNoticeGlitch(series.trim(), chapter.trim(), percent.coerceIn(-1, 100), size,
                completed.coerceIn(0, size), failed.coerceIn(0, size), current.coerceIn(1, size),
                overallPercent.coerceIn(0, 100), ko)
        }
    }
}

class DownloadServiceGlitch : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var lockedAt = 0L
    private var channelReady = false

    companion object {
        private const val CHANNEL_ID = "glitch_downloads_quiet"
        private const val LEGACY_CHANNEL_ID = "glitch_downloads"
        private const val NOTIFICATION_ID = 12791
        private const val ACCENT = 0xFF548FFF.toInt()
        private var running: DownloadServiceGlitch? = null

        fun update(notice: DownloadNoticeGlitch): Boolean {
            val service = running ?: return false
            service.show(notice)
            return true
        }

        fun retire() { running = null }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        running = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == BackgroundDownloadsGlitch.STOP) {
            BackgroundDownloadsGlitch.stopFromNotification()
            return START_NOT_STICKY
        }
        val extras = intent?.extras
        if (extras == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            val notification = build(DownloadNoticeGlitch.from(extras))
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            hold()
        } catch (_: Exception) {
            BackgroundDownloadsGlitch.unavailable()
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun hold() {
        val lock = wakeLock ?: (getSystemService(POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:downloads").apply {
                setReferenceCounted(false)
                wakeLock = this
            }
        val now = SystemClock.elapsedRealtime()
        if (lock.isHeld && now - lockedAt < 60 * 60 * 1000L) return
        lock.acquire(6 * 60 * 60 * 1000L)
        lockedAt = now
    }

    private fun show(notice: DownloadNoticeGlitch) {
        try {
            hold()
            (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).notify(NOTIFICATION_ID, build(notice))
        } catch (_: Exception) {
        }
    }

    private fun ensureChannel(ko: Boolean) {
        if (channelReady || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(CHANNEL_ID,
            if (ko) "회차 다운로드" else "Chapter downloads", NotificationManager.IMPORTANCE_LOW).apply {
            setShowBadge(false)
        }
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(channel)
        manager.deleteNotificationChannel(LEGACY_CHANNEL_ID)
        channelReady = true
    }

    private fun build(notice: DownloadNoticeGlitch): Notification {
        ensureChannel(notice.ko)
        val ko = notice.ko
        val open = PendingIntent.getActivity(this, NOTIFICATION_ID,
            Intent(this, MainActivity::class.java).setAction(BackgroundDownloadsGlitch.OPEN)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, NOTIFICATION_ID,
            Intent(this, DownloadServiceGlitch::class.java).setAction(BackgroundDownloadsGlitch.STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

        val state = when {
            notice.preparing -> if (ko) "준비 중" else "Preparing"
            else -> "${notice.percent}%"
        }
        val position = if (ko) "${notice.current}/${notice.total} 회차" else "Chapter ${notice.current} of ${notice.total}"
        val subText = "$position · $state"
        val summary = buildString {
            append(if (ko) "전체 ${notice.overallPercent}% · 완료 ${notice.completed}/${notice.total}"
                else "Overall ${notice.overallPercent}% · Done ${notice.completed}/${notice.total}")
            if (notice.failed > 0) append(if (ko) " · 실패 ${notice.failed}" else " · Failed ${notice.failed}")
        }
        val headline = notice.series.ifEmpty { notice.chapter }.ifEmpty { if (ko) "회차 다운로드" else "Chapter downloads" }
        val line = if (notice.series.isEmpty() || notice.chapter.isEmpty()) state else notice.chapter
        val expanded = listOf(notice.series, notice.chapter, "", "$position · $state", summary)
            .filterIndexed { index, text -> index == 2 || text.isNotEmpty() }
            .joinToString("\n")
        val indeterminate = notice.preparing && notice.overallPercent == 0

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_download_glitch)
            .setColor(ACCENT)
            .setContentTitle(headline)
            .setContentText(line)
            .setSubText(subText)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .addAction(0, if (ko) "모두 중지" else "Stop all", stop)
        if (Build.VERSION.SDK_INT >= 36) {
            builder.setStyle(NotificationCompat.ProgressStyle()
                .setStyledByProgress(true)
                .setProgress(notice.overallPercent)
                .setProgressIndeterminate(indeterminate))
        } else {
            builder.setStyle(NotificationCompat.BigTextStyle()
                .setBigContentTitle(if (ko) "다운로드 중 · $position" else "Downloading · $position")
                .bigText(expanded))
                .setProgress(100, notice.overallPercent, indeterminate)
        }
        return builder.build()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        BackgroundDownloadsGlitch.timedOut()
        stopSelf()
    }

    override fun onDestroy() {
        val current = running === this
        if (current) running = null
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        if (current) BackgroundDownloadsGlitch.serviceStopped()
        super.onDestroy()
    }
}
