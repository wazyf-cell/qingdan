package com.qingdan.qingdan.screenqa

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.widget.Toast

/**
 * 截屏搜题的前台服务：持有截屏会话与两个悬浮窗，点球时抓帧问模型。
 *
 * 为什么用前台服务：Android 14 起 `MediaProjection` 必须在带 `mediaProjection`
 * 类型的前台服务里取得，否则 `SecurityException`；那条通知也顺带成了「怎么关掉」
 * 的入口。
 *
 * 分工：截屏与编码在 [ScreenCapture]，窗在 [ScreenQaOverlay]，问模型经由
 * [ScreenQaChannel] 回到 Dart——三种协议与 Key 都在 Dart 侧，Kotlin 不碰 Key。
 *
 * 状态机（修「点了像没反应」）：
 * 点击 → 卡片出现并显示「正在截图」→「识别题目中」→「正在请求模型」→ 答案。
 * 全过程中球在呼吸、卡片每秒报一次已等秒数，超 20 秒补一句「模型较慢」。
 * 失败时卡片标红并给「重试」——复用上一张截图，不必重新截屏。
 */
class ScreenQaService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private var overlay: ScreenQaOverlay? = null
    private var capture: ScreenCapture? = null
    private var seq = 0
    private var busy = false

    /** 上一张截图：失败后「重试」直接复用它，省一次截屏与 180ms 等待。 */
    private var lastJpeg: String? = null

    override fun onCreate() {
        super.onCreate()
        startForegroundCompat(buildNotification())
        overlay = ScreenQaOverlay(
            this,
            onBallTap = { onBallTap() },
            onRetry = { onRetry() },
        ).also { it.attach() }
        running = true
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        val resultCode = intent?.getIntExtra(EXTRA_RESULT_CODE, -1) ?: -1
        val data = if (Build.VERSION.SDK_INT >= 33) {
            intent?.getParcelableExtra(EXTRA_DATA, Intent::class.java)
        } else {
            @Suppress("DEPRECATION") intent?.getParcelableExtra(EXTRA_DATA)
        }
        if (data != null && resultCode != 0) startProjection(resultCode, data)
        return START_NOT_STICKY
    }

    private fun startProjection(resultCode: Int, data: Intent) {
        // 上一份会话先收掉：留着没人 release 的 MediaProjection 会一直占着截屏。
        capture?.release()
        val c = ScreenCapture(this) { main.post { stopSelf() } }
        capture = c
        if (!c.start(resultCode, data)) {
            toast("截屏启动失败，请关掉后重试")
            stopSelf()
        }
    }

    private fun onBallTap() {
        val c = capture
        if (busy) {
            // 上一轮还没完：卡片已经在转圈计时，但再点一下球如果毫无反馈，
            // 用户会以为这一下也丢了——和最初那个「点了没反应」是同一类问题。
            toast("上一题还在算，等卡片出结果")
            return
        }
        if (c == null || !c.ready) {
            toast("截屏会话不可用，请关闭后重新启动")
            return
        }
        busy = true
        seq += 1
        val mySeq = seq
        lastJpeg = null
        overlay?.beginLoading("正在截图")
        overlay?.hideForCapture()
        // 等一帧：窗刚隐藏时系统还没把这一帧合成出去，立刻抓会抓到自己。
        main.postDelayed({
            Thread {
                val jpeg = c.captureJpegBase64()
                main.post {
                    if (mySeq != seq) return@post
                    overlay?.showAfterCapture()
                    if (jpeg == null) {
                        busy = false
                        overlay?.showError("截图失败：屏幕没有返回画面，请重试", canRetry = false)
                        return@post
                    }
                    lastJpeg = jpeg
                    overlay?.updateStage("识别题目中")
                    ask(jpeg, mySeq)
                }
            }.start()
        }, 180L)
    }

    /** 复用上一张截图重问，不重新截屏。 */
    private fun onRetry() {
        val jpeg = lastJpeg
        if (busy) {
            toast("还在算，等这一轮出结果")
            return
        }
        if (jpeg == null) {
            toast("没有可重试的截图，请重新点球")
            return
        }
        busy = true
        seq += 1
        val mySeq = seq
        overlay?.beginLoading("正在请求模型")
        ask(jpeg, mySeq)
    }

    private fun ask(jpegBase64: String, mySeq: Int) {
        overlay?.updateStage("正在请求模型")
        ScreenQaChannel.ask(jpegBase64) { text, error ->
            main.post {
                if (mySeq != seq) return@post
                busy = false
                if (text != null) {
                    overlay?.showAnswer(text)
                } else {
                    // 请求失败时截图还在手里：给「重试」，省掉重新截屏。
                    overlay?.showError("没答出来：${error ?: "未知原因"}", canRetry = true)
                }
            }
        }
    }

    private fun buildNotification(): Notification {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "截屏搜题", NotificationManager.IMPORTANCE_LOW),
            )
        }
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, com.qingdan.qingdan.MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val stop = PendingIntent.getService(
            this, 1,
            Intent(this, ScreenQaService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION") Notification.Builder(this)
        }
        return builder
            .setContentTitle("截屏搜题运行中")
            // 通知栏那行只显示十几个字：写短句，点通知本身就会回到 qingdan。
            .setContentText("点「题」小球截屏搜题")
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setContentIntent(open)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "停止", stop)
            .setOngoing(true)
            .build()
    }

    private fun startForegroundCompat(n: Notification) {
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    /** 连点时的提示：先取消上一条，否则 LENGTH_LONG 会排成一串。 */
    private var lastToast: Toast? = null

    private fun toast(text: String) {
        lastToast?.cancel()
        lastToast = Toast.makeText(this, text, Toast.LENGTH_SHORT).also { it.show() }
    }

    override fun onDestroy() {
        running = false
        seq += 1
        busy = false
        lastJpeg = null
        lastToast?.cancel()
        lastToast = null
        overlay?.detach()
        overlay = null
        capture?.release()
        capture = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        private const val CHANNEL = "screen_qa"
        private const val NOTIF_ID = 2301
        const val ACTION_STOP = "com.qingdan.qingdan.screenqa.STOP"
        const val EXTRA_RESULT_CODE = "proj_result_code"
        const val EXTRA_DATA = "proj_data"

        @Volatile
        var running: Boolean = false
            private set
    }
}
