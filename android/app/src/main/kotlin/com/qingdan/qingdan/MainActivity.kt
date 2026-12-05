package com.qingdan.qingdan

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        SystemIntents.register(this, engine)
        PickupIntents.register(this, engine)
        FileIntents.register(this, engine)
        AppNav.register(engine)
        com.qingdan.qingdan.widgets.WidgetsChannel.register(engine, this)
        com.qingdan.qingdan.screenqa.ScreenQaChannel.register(this, engine)
    }

    /**
     * 有的 ROM 从「显示在其他应用上层」设置页返回时不发 onActivityResult，
     * 只有 onResume；截屏通道据此继续下一步授权。
     */
    override fun onResume() {
        super.onResume()
        com.qingdan.qingdan.screenqa.ScreenQaChannel.onResume(this)
    }

    /** Activity 销毁时断开截屏通道对它的引用（悬浮服务可能在后台继续跑）。 */
    override fun onDestroy() {
        com.qingdan.qingdan.screenqa.ScreenQaChannel.detach(this)
        super.onDestroy()
    }

    /** 冷启动：快捷方式带来的 intent 只能在这里取。 */
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        AppNav.handle(intent)
    }

    /** 热启动（singleTop）：应用已在后台时点快捷方式走到这里。 */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        AppNav.handle(intent)
    }

    /**
     * 系统对话框的结果回传：SAF「另存为」与截屏搜题的两个授权
     * （悬浮窗权限、截屏授权）各认各的请求码，互不吞掉。
     */
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (com.qingdan.qingdan.screenqa.ScreenQaChannel
                .handleActivityResult(requestCode, resultCode, data)
        ) {
            return
        }
        if (!FileIntents.handleActivityResult(requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }
}
