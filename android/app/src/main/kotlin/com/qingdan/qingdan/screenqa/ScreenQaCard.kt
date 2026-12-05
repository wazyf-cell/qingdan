package com.qingdan.qingdan.screenqa

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Gravity
import android.view.View
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast

/**
 * 答案卡片：一张能滚动、能复制、能重试、能关掉的悬浮窗内容。
 *
 * 从 [ScreenQaOverlay] 里拆出来只为守「单文件 ≤300 行」；窗口的增删仍由
 * overlay 管，这里只管自己长什么样、复制到哪儿。
 *
 * 样式取自真机第一版验收时的问题：标题和正文一个字号（像一句话不像标题）、
 * 「复制」是系统默认灰按钮（在白色卡片上几乎看不见）、换新答案后还停在上一题
 * 的滚动位置。
 *
 * 第二版加了「加载态」：真机上点完球到出答案之间最长要 90 秒（45 秒超时 +
 * 一次重试），而卡片此前只在最后才出现——用户以为自己点空了。现在卡片在
 * 点击当下就出现，显示转圈 + 当前阶段 + 已经等了几秒，超 20 秒补一句「模型较慢」。
 */
class ScreenQaCard(
    private val context: Context,
    private val onClose: () -> Unit,
    private val onRetry: () -> Unit,
) {
    val view: LinearLayout = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        background = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(12).toFloat()
            setColor(0xF7FFFFFF.toInt())
            setStroke(dp(1), 0x22000000)
        }
        setPadding(dp(12), dp(6), dp(12), dp(6))
        elevation = dp(8).toFloat()
        // 点卡片本身不应该穿透到下面的应用里。
        setOnClickListener { }
    }

    private val title: TextView
    private val loadingRow: LinearLayout
    private val status: TextView
    private val scroll: ScrollView
    private val answer: TextView
    private val copy: TextView
    private val retry: TextView

    private val ticker = Handler(Looper.getMainLooper())
    private var stage: String = ""
    private var startedAt = 0L
    private var ticking = false

    init {
        val header = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        title = TextView(context).apply {
            text = TITLE_ANSWER
            setTextColor(0xFF1F1F1F.toInt())
            textSize = 13f
            typeface = Typeface.DEFAULT_BOLD
            layoutParams = LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f,
            )
        }
        val close = TextView(context).apply {
            text = "×"
            setTextColor(0xFF5F6368.toInt())
            textSize = 22f
            setPadding(dp(14), 0, dp(2), dp(6))
            setOnClickListener { onClose() }
        }
        header.addView(title)
        header.addView(close)

        // 加载行：转圈 + 「正在截图 · 已等 3 秒」。转圈用系统的小号圆形
        // ProgressBar，不自己画——各家 ROM 的动画帧率不一致，自绘容易卡。
        status = TextView(context).apply {
            setTextColor(0xFF444444.toInt())
            textSize = 13f
            setLineSpacing(dp(2).toFloat(), 1f)
            layoutParams = LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f,
            )
        }
        loadingRow = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(14), 0, dp(14))
            addView(ProgressBar(context, null, android.R.attr.progressBarStyleSmall).apply {
                isIndeterminate = true
                layoutParams = LinearLayout.LayoutParams(dp(20), dp(20))
            })
            addView(status)
        }

        answer = TextView(context).apply {
            setTextColor(0xFF222222.toInt())
            textSize = 14f
            setLineSpacing(dp(3).toFloat(), 1f)
            setTextIsSelectable(true)
        }
        scroll = ScrollView(context).apply {
            addView(answer)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f,
            )
        }

        val footer = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.END
            setPadding(0, dp(2), 0, dp(2))
        }
        retry = footerButton("重试", 0xFF5F6368.toInt(), 0x145F6368) { onRetry() }
        copy = footerButton("复制", 0xFF1E88E5.toInt(), 0x141E88E5) {
            val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText("截屏答案", answer.text))
            Toast.makeText(context, "已复制", Toast.LENGTH_SHORT).show()
        }
        footer.addView(retry)
        footer.addView(copy)

        view.addView(header)
        view.addView(loadingRow)
        view.addView(scroll)
        view.addView(footer)

        // 初始就是「加载中」的样子，避免第一帧闪一下空卡片。
        scroll.visibility = View.GONE
        retry.visibility = View.GONE
        copy.visibility = View.GONE
    }

    /** 进入加载态。[stage] 是当前在做的事，换阶段时计时不清零。 */
    fun showLoading(stage: String) {
        this.stage = stage
        if (!ticking) {
            ticking = true
            startedAt = SystemClock.elapsedRealtime()
            ticker.postDelayed(tick, 1_000L)
        }
        renderStatus()
        title.text = TITLE_ANSWER
        loadingRow.visibility = View.VISIBLE
        scroll.visibility = View.GONE
        retry.visibility = View.GONE
        copy.visibility = View.GONE
        answer.text = ""
        view.visibility = View.VISIBLE
    }

    /** 换一份答案：同时滚回顶部——上一题滚到底的位置对新答案没有意义。 */
    fun show(text: String) {
        stopLoading()
        title.text = TITLE_ANSWER
        answer.setTextColor(0xFF222222.toInt())
        answer.text = text
        scroll.scrollTo(0, 0)
        // 成功态不给「重试」：答案已经在眼前，再按一次只会白等一轮。
        retry.visibility = View.GONE
        view.visibility = View.VISIBLE
    }

    /**
     * 失败也走正文区，但标红并改标题：和「答案」一眼能分开。
     *
     * [canRetry] 为 false 时不显示「重试」——截图本身没抓到的话，复用上一张
     * 截图这条路不存在，按钮摆在那儿只会再弹一句「没有可重试的截图」。
     */
    fun showError(text: String, canRetry: Boolean) {
        show(text)
        title.text = TITLE_ERROR
        answer.setTextColor(0xFFC62828.toInt())
        retry.visibility = if (canRetry) View.VISIBLE else View.GONE
    }

    /** 卡片被移除时停表，否则 Handler 会一直每秒跑。 */
    fun stop() {
        ticking = false
        ticker.removeCallbacks(tick)
    }

    private val tick = object : Runnable {
        override fun run() {
            if (!ticking) return
            renderStatus()
            ticker.postDelayed(this, 1_000L)
        }
    }

    private fun renderStatus() {
        val sec = ((SystemClock.elapsedRealtime() - startedAt) / 1_000L).toInt()
        val suffix = if (sec >= SLOW_SECONDS) " · 模型较慢，仍在等待" else ""
        status.text = "$stage · 已等 $sec 秒$suffix"
    }

    /**
     * 收掉加载态，露出正文。
     *
     * 这里**不**碰「重试」的可见性：成功与失败对它的要求相反，写在这里
     * 会让成功态也冒出「重试」（上一版就是这么错的）。由 [show] 与
     * [showError] 各自决定。
     */
    private fun stopLoading() {
        stop()
        loadingRow.visibility = View.GONE
        scroll.visibility = View.VISIBLE
        copy.visibility = View.VISIBLE
    }

    private fun footerButton(
        label: String,
        textColor: Int,
        bgColor: Int,
        onClick: () -> Unit,
    ): TextView = TextView(context).apply {
        text = label
        setTextColor(textColor)
        textSize = 13f
        typeface = Typeface.DEFAULT_BOLD
        setPadding(dp(10), dp(4), dp(10), dp(4))
        background = GradientDrawable().apply {
            cornerRadius = dp(6).toFloat()
            setColor(bgColor)
        }
        setOnClickListener { onClick() }
    }

    private fun dp(v: Int): Int =
        (v * context.resources.displayMetrics.density).toInt()

    private companion object {
        const val TITLE_ANSWER = "截屏答案"
        const val TITLE_ERROR = "截屏搜题 · 没成功"
        const val SLOW_SECONDS = 20
    }
}
