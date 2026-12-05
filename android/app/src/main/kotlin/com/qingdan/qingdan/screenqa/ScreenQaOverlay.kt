package com.qingdan.qingdan.screenqa

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.TextView
import android.widget.Toast
import kotlin.math.abs
import kotlin.math.min

/**
 * 截屏搜题的两个悬浮窗：一个可拖动的圆球，一张显示答案的卡片。
 *
 * 布局全部用代码搭，不新增 layout 资源：这两个窗只在悬浮服务里用，
 * XML 反而要多维护一份索引。卡片本体在 [ScreenQaCard]，这里只管
 * 窗口的增删、拖动与位置持久化。
 *
 * 参考来源：`相关来源或素材/屏幕答题助手_5.0.apk` 的
 * `com.qaassistant.screenqa.FloatingService#createBall / createResultWindow`
 * （原包 5.0，反编译于 2026-12-05）。这里保留「TYPE_APPLICATION_OVERLAY +
 * 拖动 + 位置持久化」的形状，去掉它那张带版本号与取景框的卡片——qingdan 的
 * 卡片只显示答案本身。
 */
class ScreenQaOverlay(
    private val context: Context,
    private val onBallTap: () -> Unit,
    private val onRetry: () -> Unit,
) {
    private val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val prefs = context.getSharedPreferences(PREF, Context.MODE_PRIVATE)
    private val metrics = context.resources.displayMetrics

    private val ball: TextView = buildBall()
    private val card = ScreenQaCard(context, onClose = { hideAnswer() }, onRetry = { onRetry() })

    private var pulse: ValueAnimator? = null

    private lateinit var ballLp: WindowManager.LayoutParams
    private lateinit var cardLp: WindowManager.LayoutParams
    private var cardShown = false
    private var capturedHide = false

    private var downX = 0f
    private var downY = 0f
    private var startX = 0
    private var startY = 0

    /** 挂上两个窗。只在服务 onCreate 里调一次。 */
    fun attach() {
        if (ball.parent != null) return
        val size = dp(56)
        ballLp = WindowManager.LayoutParams(
            size, size,
            windowType(), FLAG_NOT_FOCUSABLE or FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = prefs.getInt(KEY_BALL_X, metrics.widthPixels - size - dp(12))
            y = prefs.getInt(KEY_BALL_Y, metrics.heightPixels / 3)
        }
        clampBall()
        val cardH = dp(300)
        cardLp = WindowManager.LayoutParams(
            min(metrics.widthPixels - dp(32), dp(340)),
            cardH,
            windowType(), FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            // 卡片不能拖，位置就不该持久化：题在画面上半部分时，卡片贴底放，
            // 不要把题目自己盖住。旧版本存过 card_* 的那两个键，这里不再读。
            x = dp(16)
            y = metrics.heightPixels - cardH - dp(88)
        }
        clampCard()
        try {
            wm.addView(ball, ballLp)
        } catch (e: Exception) {
            // 悬浮窗权限在启动后被用户撤掉时 addView 会抛 BadTokenException。
            Toast.makeText(context, "悬浮球加不上：请检查「显示在其他应用上层」权限",
                Toast.LENGTH_LONG).show()
        }
    }

    /** 悬浮球被点之后先把自己藏起来：截图里不该出现自己的窗。 */
    fun hideForCapture() {
        capturedHide = true
        ball.visibility = View.GONE
        if (cardShown) card.view.visibility = View.GONE
    }

    fun showAfterCapture() {
        if (!capturedHide) return
        capturedHide = false
        ball.visibility = View.VISIBLE
        if (cardShown) card.view.visibility = View.VISIBLE
    }

    /**
     * 进入等待态：球变成呼吸的「…」，卡片立刻出现并开始计时。
     *
     * 这一版的核心改动——以前球在抓完帧就恢复成「题」，请求期间的几十秒里
     * 屏幕上没有任何变化，用户以为点空了。
     */
    fun beginLoading(stage: String) {
        showCard()
        card.showLoading(stage)
        ball.text = "…"
        startPulse()
    }

    /** 换阶段（截图中 → 识别中 → 请求中），计时不清零。 */
    fun updateStage(stage: String) {
        card.showLoading(stage)
    }

    fun showAnswer(text: String) {
        endPulse()
        showCard()
        card.show(text)
    }

    fun showError(text: String, canRetry: Boolean) {
        endPulse()
        showCard()
        card.showError(text, canRetry)
    }

    fun hideAnswer() {
        endPulse()
        if (cardShown) {
            card.stop()
            try {
                wm.removeView(card.view)
            } catch (_: Exception) {
            }
            cardShown = false
        }
        // 关掉卡片时把球摆回来：卡片一关，屏幕上不该什么都不剩。
        ball.visibility = View.VISIBLE
    }

    fun detach() {
        endPulse()
        try {
            if (ball.parent != null) wm.removeView(ball)
        } catch (_: Exception) {
        }
        hideAnswer()
    }

    private fun showCard() {
        if (!cardShown) {
            try {
                wm.addView(card.view, cardLp)
                cardShown = true
            } catch (_: Exception) {
                // 权限被撤或窗口已失效：球还在，用户能再点一次。
            }
        }
        card.view.visibility = View.VISIBLE
    }

    /** 球的呼吸动画：等待期间唯一一直在动的信号。 */
    private fun startPulse() {
        if (pulse != null) return
        ball.alpha = 1f
        pulse = ValueAnimator.ofFloat(1f, 0.35f).apply {
            duration = 620L
            repeatCount = ValueAnimator.INFINITE
            repeatMode = ValueAnimator.REVERSE
            addUpdateListener { ball.alpha = it.animatedValue as Float }
            start()
        }
    }

    private fun endPulse() {
        pulse?.cancel()
        pulse = null
        ball.alpha = 1f
        ball.text = "题"
    }

    private fun windowType(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE

    private fun buildBall(): TextView = TextView(context).apply {
        text = "题"
        setTextColor(Color.WHITE)
        textSize = 16f
        gravity = Gravity.CENTER
        background = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(0xE61E88E5.toInt())
            setStroke(dp(1), 0x66FFFFFF)
        }
        elevation = dp(6).toFloat()
        setOnTouchListener(dragListener { onBallTap() })
    }

    /** 拖动；移动小于阈值时当作点击（与系统悬浮球的习惯一致）。 */
    private fun dragListener(onTap: () -> Unit) = View.OnTouchListener { view, event ->
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = event.rawX
                downY = event.rawY
                startX = ballLp.x
                startY = ballLp.y
                true
            }
            MotionEvent.ACTION_MOVE -> {
                ballLp.x = (startX + event.rawX - downX).toInt()
                ballLp.y = (startY + event.rawY - downY).toInt()
                // FLAG_LAYOUT_NO_LIMITS 会放任坐标跑出屏幕：拖出去就再也点不到了。
                clampBall()
                try {
                    wm.updateViewLayout(ball, ballLp)
                } catch (_: Exception) {
                }
                true
            }
            MotionEvent.ACTION_UP -> {
                savePositions()
                if (abs(event.rawX - downX) < dp(8) && abs(event.rawY - downY) < dp(8)) {
                    onTap()
                }
                true
            }
            else -> false
        }
    }

    /** 球必须整颗留在屏幕里；贴边留 4dp，免得手指够不着。 */
    private fun clampBall() {
        val size = ballLp.width
        ballLp.x = ballLp.x.coerceIn(dp(4), metrics.widthPixels - size - dp(4))
        ballLp.y = ballLp.y.coerceIn(dp(4), metrics.heightPixels - size - dp(4))
    }

    /** 卡片不许跑出屏幕：坐标是持久化的，换过分辨率/转过屏就可能越界。 */
    private fun clampCard() {
        cardLp.x = cardLp.x.coerceIn(0, maxOf(0, metrics.widthPixels - cardLp.width))
        cardLp.y = cardLp.y.coerceIn(0, maxOf(0, metrics.heightPixels - cardLp.height))
    }

    private fun savePositions() {
        prefs.edit()
            .putInt(KEY_BALL_X, ballLp.x)
            .putInt(KEY_BALL_Y, ballLp.y)
            .apply()
    }

    private fun dp(v: Int): Int = (v * metrics.density).toInt()

    private companion object {
        const val PREF = "screen_qa_float"
        const val KEY_BALL_X = "ball_x"
        const val KEY_BALL_Y = "ball_y"
        const val FLAG_NOT_FOCUSABLE = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
        const val FLAG_LAYOUT_NO_LIMITS = WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
    }
}
