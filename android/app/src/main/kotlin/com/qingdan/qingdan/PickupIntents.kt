package com.qingdan.qingdan

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 取件码快捷入口的 Android 侧（数据与顺序见 `lib/domain/pickup_sites.dart`）。
 *
 * 为什么单独一条通道而不是塞进 [SystemIntents]：那条通道的契约是「只开系统页与
 * http(s) 网页」，放行任意 scheme 会把它从「设置页助手」变成「任意 App 跳板」，
 * 而这里确实需要 `taobao://` / `cainiao://` / `openjd://` 这类只有对应 App 才认的
 * scheme。职责分开，两边的白名单各自收窄。
 *
 * 契约与 SystemIntents 一致：**只返回 bool，永不抛异常**。深链没有接收方
 * （没装那个 App、或 Android 11+ 的包可见性没配对）都折算成 false，由 Dart 侧
 * 继续下一步。
 */
object PickupIntents {
    /** 与 lib/platform/pickup_launcher.dart 的通道名成对，改一边必须改另一边。 */
    private const val CHANNEL = "qingdan/pickup"

    /** 明确不让跳的 scheme：能落地的本地文件、能触发别的东西的伪协议。 */
    private val BLOCKED_SCHEMES =
        setOf("file", "content", "javascript", "data", "intent", "android-app", "about")

    fun register(activity: FlutterActivity, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, reply ->
            when (call.method) {
                // 打开一个 App 深链。scheme 必须是「字母开头 + 字母数字+.-」的正常形式，
                // 且不在黑名单里；http(s) 也放行（有的平台只给网页链接）。
                "openUrl" -> reply.success(
                    call.argument<String>("url")
                        ?.let { Uri.parse(it) }
                        ?.takeIf { allowedScheme(it.scheme) }
                        ?.let { start(activity, Intent(Intent.ACTION_VIEW, it)) }
                        ?: false,
                )
                // 启动包名对应的 App 首页（不指定页面）：深链全失败后的倒数第二步。
                "launchPackage" -> reply.success(
                    call.argument<String>("package")
                        ?.takeIf { it.isNotBlank() }
                        ?.let { pkg ->
                            activity.packageManager.getLaunchIntentForPackage(pkg)
                                ?.let { start(activity, it) }
                        } ?: false,
                )
                else -> reply.notImplemented()
            }
        }
    }

    /**
     * scheme 白名单：空 scheme、含非法字符、命中黑名单一律拒绝。
     *
     * 不做「只允许这五个」的硬编码——站点目录是可扩的，加一条就得多改一处原生
     * 代码是最容易漏的地方。这里只挡「能落到本地文件或触发系统动作」的那批。
     */
    private fun allowedScheme(scheme: String?): Boolean {
        if (scheme.isNullOrBlank()) return false
        if (scheme.lowercase() in BLOCKED_SCHEMES) return false
        return scheme.first().isLetter() &&
            scheme.all { it.isLetterOrDigit() || it == '+' || it == '.' || it == '-' }
    }

    private fun start(activity: FlutterActivity, intent: Intent): Boolean =
        try {
            activity.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false // 个别 ROM 的包可见性拦截会走到这里，同样按「打不开」处理
        }
}
