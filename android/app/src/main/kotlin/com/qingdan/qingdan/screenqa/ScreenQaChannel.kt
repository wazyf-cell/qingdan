package com.qingdan.qingdan.screenqa

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.widget.Toast
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 截屏搜题的通道与授权流程（Dart ↔ Android）。
 *
 * 两个系统对话框只能从 Activity 起：`Settings.ACTION_MANAGE_OVERLAY_PERMISSION`
 * 和 `MediaProjectionManager.createScreenCaptureIntent()`。所以「启动」是一个
 * 异步过程：Dart 调 `start` → 这里弹框 → 用户在系统界面点完 → 回 Activity
 * 的 onActivityResult → 起服务 → 才把 bool 交回 Dart。期间那个 `Result`
 * 必须先存着，不能提前 success。
 */
object ScreenQaChannel {
    private const val CHANNEL = "qingdan/screen_qa"
    private const val REQ_OVERLAY = 8901
    private const val REQ_PROJECTION = 8902

    private var channel: MethodChannel? = null
    private var activity: Activity? = null
    private var pendingStart: MethodChannel.Result? = null
    private var awaitingOverlay = false

    fun register(activity: Activity, engine: FlutterEngine) {
        this.activity = activity
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> start(call, result)
                "stop" -> {
                    stopService(activity)
                    result.success(true)
                }
                "status" -> result.success(ScreenQaService.running)
                else -> result.notImplemented()
            }
        }
    }

    /** 悬浮球被点之后由服务调用：把 base64 截图交给 Dart 去问模型。 */
    fun ask(jpegBase64: String, onDone: (String?, String?) -> Unit) {
        val ch = channel
        if (ch == null) {
            onDone(null, "qingdan 的答题通道没接上，请先打开 qingdan 再试")
            return
        }
        val reply = object : MethodChannel.Result {
            override fun success(result: Any?) {
                val map = result as? Map<*, *>
                val text = map?.get("text") as? String
                val error = map?.get("error") as? String
                onDone(text, error)
            }

            override fun error(code: String, message: String?, details: Any?) {
                onDone(null, message ?: code)
            }

            override fun notImplemented() {
                onDone(null, "qingdan 版本太旧，截屏搜题通道不可用")
            }
        }
        try {
            ch.invokeMethod("ask", mapOf("image" to "data:image/jpeg;base64,$jpegBase64"), reply)
        } catch (e: Exception) {
            // 引擎已经随 Activity 销毁：这条回不到 Dart 了，直接给一句能读的话。
            android.util.Log.w("ScreenQaChannel", "ask failed", e)
            onDone(null, "qingdan 已在后台退出，重新打开一次再点")
        }
    }

    /** Activity 销毁时断开引用，避免把整棵 View 树一起留住。 */
    fun detach(act: Activity) {
        if (activity === act) activity = null
    }

    /**
     * 有的 ROM（荣耀/华为等）从权限页返回时不发 `onActivityResult`，只有 onResume。
     * 这里补一次；`awaitingOverlay` 防止两条路径各弹一次截屏授权。
     */
    fun onResume(act: Activity) {
        if (activity !== act || !awaitingOverlay) return
        awaitingOverlay = false
        if (Settings.canDrawOverlays(act)) requestProjection(act) else finish(false)
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        val act = activity
        if (act == null || act.isFinishing) {
            result.success(false)
            return
        }
        // 服务已经在跑（Dart 侧状态没刷新时再点一次）：不要重复申请授权，
        // 否则会多出一个 MediaProjection，旧的那个没人 release。
        if (ScreenQaService.running) {
            result.success(true)
            return
        }
        pendingStart?.success(false)
        pendingStart = result
        if (!Settings.canDrawOverlays(act)) {
            toast(act, "先授予「显示在其他应用上层」权限")
            awaitingOverlay = true
            try {
                act.startActivityForResult(
                    Intent(
                        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        Uri.parse("package:${act.packageName}"),
                    ),
                    REQ_OVERLAY,
                )
            } catch (_: Exception) {
                finish(false)
            }
            return
        }
        requestProjection(act)
    }

    private fun requestProjection(act: Activity) {
        try {
            val mpm = act.getSystemService(Context.MEDIA_PROJECTION_SERVICE)
                as MediaProjectionManager
            // Android 14 起的对话框默认是「共享一个应用」：选它只会截到那一个 App，
            // 切到别的 App 再点球就截到别的东西（甚至是 qingdan 自己）。
            toast(act, "截屏对话框里请选「共享整个屏幕」")
            act.startActivityForResult(mpm.createScreenCaptureIntent(), REQ_PROJECTION)
        } catch (e: Exception) {
            toast(act, "申请截屏授权失败：${e.message ?: e}")
            finish(false)
        }
    }

    /** MainActivity#onActivityResult 转过来；返回 true 表示是本通道的请求码。 */
    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val act = activity ?: return requestCode == REQ_OVERLAY || requestCode == REQ_PROJECTION
        when (requestCode) {
            REQ_OVERLAY -> {
                // onResume 已经处理过（那条路径会先把 awaitingOverlay 清掉），这里只消费。
                if (!awaitingOverlay) return true
                awaitingOverlay = false
                if (Settings.canDrawOverlays(act)) {
                    requestProjection(act)
                } else {
                    toast(act, "没有悬浮窗权限，截屏搜题启动不了")
                    finish(false)
                }
                return true
            }
            REQ_PROJECTION -> {
                if (resultCode == Activity.RESULT_OK && data != null) {
                    startService(act, resultCode, data)
                    finish(true)
                } else {
                    toast(act, "没有截屏授权，截屏搜题启动不了")
                    finish(false)
                }
                return true
            }
            else -> return false
        }
    }

    private fun startService(act: Activity, resultCode: Int, data: Intent) {
        val intent = Intent(act, ScreenQaService::class.java).apply {
            putExtra(ScreenQaService.EXTRA_RESULT_CODE, resultCode)
            putExtra(ScreenQaService.EXTRA_DATA, data)
        }
        if (Build.VERSION.SDK_INT >= 26) {
            act.startForegroundService(intent)
        } else {
            act.startService(intent)
        }
    }

    private fun stopService(act: Activity) {
        act.stopService(Intent(act, ScreenQaService::class.java))
    }

    private fun finish(ok: Boolean) {
        pendingStart?.success(ok)
        pendingStart = null
    }

    private fun toast(act: Activity, text: String) {
        Toast.makeText(act, text, Toast.LENGTH_LONG).show()
    }
}
