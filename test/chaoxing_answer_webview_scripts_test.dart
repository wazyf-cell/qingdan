/// 边界：本组是**字符串级断言**，只锁定 `chaoxing_answer_webview.dart` 里两段
/// 注入脚本的判定口径，不验证 JS 运行时行为（项目没有 JS 运行时）。
///
/// 为什么值得锁：
/// 1. `kAutoAdvanceJs` 每次页面加载都会执行。2026-12-02 之前它只靠「页面上有没有
///    `input[onclick="jump()"]`」自限，单题页/整卷页上万一有同名元素就会被弹走。
///    现在只认壳页路径 `/work/phone/task-work`，这条闸门一旦被删，症状是
///    「答到一半页面自己跳回任务入口」——真机上极难复现，所以钉在这里。
/// 2. 同一文档里只跳一次（`__qdAutoJumped`），跳不动要复位，否则壳页偶发没渲染完
///    就永久失去自动跳转能力。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_webview.dart';

void main() {
  group('kAutoAdvanceJs 的 URL 闸门', () {
    final String js = kAutoAdvanceJs;

    test('只认壳页路径，其它页面直接返回 skip', () {
      expect(js, contains("location.pathname.indexOf('/work/phone/task-work') < 0"));
      expect(js, contains("return 'skip:not-shell';"));
    });

    test('闸门在点 jump 之前：先判路径再找按钮', () {
      final int gateAt = js.indexOf("indexOf('/work/phone/task-work')");
      final int btnAt = js.indexOf('input[onclick="jump()"]');
      expect(gateAt, greaterThanOrEqualTo(0));
      expect(btnAt, greaterThan(gateAt));
    });

    test('同一文档只跳一次，失败/没按钮时复位', () {
      expect(js, contains('window.__qdAutoJumped'));
      // 置位在找按钮之前：即使后面抛异常也不会反复重入。
      expect(js.indexOf('window.__qdAutoJumped = 1'),
          lessThan(js.indexOf('typeof window.jump')));
      // 两条失败出口都必须复位，否则壳页渲染慢一次就永远不跳了。
      expect(js, contains("window.__qdAutoJumped = 0; return 'noop';"));
      expect(js, contains("window.__qdAutoJumped = 0; return 'error:'"));
    });

    test('仍会强制覆盖 processOpenUrl（页面自己会再定义一次）', () {
      expect(js, contains('window.processOpenUrl = function (u) { if (u) location.href = u; };'));
    });
  });

  group('kChaoxingBridgeShim', () {
    test('提供 processOpenUrl 与 closeWebview 两个垫片', () {
      expect(kChaoxingBridgeShim, contains('window.processOpenUrl'));
      expect(kChaoxingBridgeShim, contains('window.closeWebview'));
    });

    test('垫片不主动跳转（只在被调用时跳）', () {
      // 文档开头就 location.href 会把所有页面直接弹走。
      expect(kChaoxingBridgeShim.contains('location.href = url'), isTrue);
      expect(kChaoxingBridgeShim.contains('location.href = "'), isFalse);
      expect(kChaoxingBridgeShim.contains("location.href = '"), isFalse);
    });
  });

  group('WebView 设置', () {
    test('桌面 UA + DOM storage 开启', () {
      final settings = answerWebViewSettings();
      expect(settings.userAgent, kDesktopUserAgent);
      expect(settings.domStorageEnabled, isTrue);
      expect(settings.javaScriptEnabled, isTrue);
    });

    test('桥垫片注入时机是文档开头', () {
      final scripts = answerUserScripts();
      expect(scripts.length, 1);
      expect(scripts.first.source, kChaoxingBridgeShim);
    });
  });
}
