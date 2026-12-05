package com.qingdan.qingdan.screenqa

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast

/**
 * 答案卡片：一张能滚动、能复制、能关掉的悬浮窗内容。
 *
 * 从 [ScreenQaOverlay] 里拆出来只为守「单文件 ≤300 行」；窗口的增删仍由
 * overlay 管，这里只管自己长什么样、复制到哪儿。
 *
 * 样式取自真机第一版验收时的问题：标题和正文一个字号（像一句话不像标题）、
 * 「复制」是系统默认灰按钮（在白色卡片上几乎看不见）、换新答案后还停在上一题
 * 的滚动位置。
 */
class ScreenQaCard(
    private val context: Context,
    private val onClose: () -> Unit,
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

    private val scroll: ScrollView
    private val answer: TextView

    init {
        val header = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val title = TextView(context).apply {
            text = "截屏答案"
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
        val copy = TextView(context).apply {
            text = "复制"
            setTextColor(0xFF1E88E5.toInt())
            textSize = 13f
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(10), dp(4), dp(10), dp(4))
            background = GradientDrawable().apply {
                cornerRadius = dp(6).toFloat()
                setColor(0x141E88E5)
            }
            setOnClickListener {
                val cm = context.getSystemService(Context.CLIPBOARD_SERVICE)
                    as ClipboardManager
                cm.setPrimaryClip(ClipData.newPlainText("截屏答案", answer.text))
                Toast.makeText(context, "已复制", Toast.LENGTH_SHORT).show()
            }
        }
        footer.addView(copy)

        view.addView(header)
        view.addView(scroll)
        view.addView(footer)
    }

    /** 换一份答案：同时滚回顶部——上一题滚到底的位置对新答案没有意义。 */
    fun show(text: String) {
        answer.text = text
        scroll.scrollTo(0, 0)
        view.visibility = View.VISIBLE
    }

    private fun dp(v: Int): Int =
        (v * context.resources.displayMetrics.density).toInt()
}
