/// 答题页的 WebView 装配（M7.1）。
///
/// 从页面拆出来只为守住 300 行；行为与原来一致——只读页面、由页面桥执行 JS。
///
/// 2026-11-30 真机定位到的两件事：
///  1. 学习通 H5 的跳转靠 `processOpenUrl()` 这个**原生桥**，普通 WebView 里没有，
///     点「继续答题」直接抛异常，看起来就是「整页点了没反应」。这里补一个垫片。
///  2. 手机版「作业」只是一层壳，真正的答题页要 `jump()` 过去；壳页加载完就替用户点一下。
library;

import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// 桌面 UA：学习通网页版按桌面渲染，整卷预览与 UEditor 才完整。
const String kDesktopUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

/// 测试注入点：没接插件时换成占位 Widget。
typedef AnswerWebViewBuilder = Widget Function(
    BuildContext context, String url,
    void Function(InAppWebViewController controller) onCreated);

/// 学习通原生桥的最小垫片：只把 URL 当普通跳转处理。
///
/// 页面里 `jump()` 的写法是 `processOpenUrl(url, "", 1)`。
/// 页面**自己**也声明了一个 `processOpenUrl`（等原生注入后挂上去的桩），
/// 所以这里不能「有就跳过」，必须无条件覆盖成真正会跳转的实现。
const String kChaoxingBridgeShim = r'''
(function () {
  window.processOpenUrl = function (url) {
    if (url) location.href = url;
  };
  window.closeWebview = function () {};
})();
''';

/// 停在「作业」壳页时替用户点一下「继续答题」。
///
/// 页面自己会在后面的脚本里重新定义 `processOpenUrl`（覆盖掉文档开头注入的垫片），
/// 所以这里调用前再强制覆盖一次，保证 `jump()` 真的能跳。
///
/// 2026-12-02 补 URL 闸门：这段脚本是**每次加载都执行**的，此前只靠「页面上有没有
/// `input[onclick="jump()"]`」自限。手机版单题页 / 电脑版整卷页上如果碰巧也有同名
/// 元素，就会被从正在作答的页面弹走。现在只认 `/work/phone/task-work` 这一个壳页
/// 路径，并在同一次文档里只跳一次（`__qdAutoJumped`），跳不动就复位留待下次加载。
const String kAutoAdvanceJs = r'''
(function () {
  window.processOpenUrl = function (u) { if (u) location.href = u; };
  if (location.pathname.indexOf('/work/phone/task-work') < 0) return 'skip:not-shell';
  if (window.__qdAutoJumped) return 'skip:done';
  window.__qdAutoJumped = 1;
  var btn = document.querySelector('input[onclick="jump()"]');
  if (!btn || typeof window.jump !== 'function') { window.__qdAutoJumped = 0; return 'noop'; }
  try { window.jump(); return 'jumped'; } catch (e) { window.__qdAutoJumped = 0; return 'error:' + e; }
})();
''';

/// 答题页的 WebView 设置。可见的那个与预取用的隐藏 WebView 共用一份，
/// 免得两边渲染 / DOM storage / UA 不一致，读出来的题跟填进去的对不上。
InAppWebViewSettings answerWebViewSettings() => InAppWebViewSettings(
      javaScriptEnabled: true,
      // Android WebView 的 DOM storage 默认是关的；学习通页面启动时就要读写它。
      domStorageEnabled: true,
      databaseEnabled: true,
      thirdPartyCookiesEnabled: true,
      mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
      userAgent: kDesktopUserAgent,
    );

/// 文档开头注入的原生桥垫片（可见 / 隐藏 WebView 共用）。
UnmodifiableListView<UserScript> answerUserScripts() =>
    UnmodifiableListView<UserScript>(<UserScript>[
      UserScript(
        source: kChaoxingBridgeShim,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
      ),
    ]);

/// 默认 WebView：打开题目页，把控制器交回页面。
///
/// [onPageFinished] 每次加载完调一次（含壳页自动跳转后的第二、三次加载），
/// 答题页用它做「整卷 / 单题」路径判定；不传就是原来的行为。
Widget buildAnswerWebView(BuildContext context, String url,
        void Function(InAppWebViewController) onCreated,
        {Future<void> Function(InAppWebViewController, String? url)?
            onPageFinished}) =>
    InAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(url)),
      initialSettings: answerWebViewSettings(),
      initialUserScripts: answerUserScripts(),
      onWebViewCreated: (InAppWebViewController c) => onCreated(c),
      onLoadStop: (InAppWebViewController c, WebUri? u) async {
        await c.evaluateJavascript(source: kAutoAdvanceJs);
        await onPageFinished?.call(c, u?.toString());
      },
    );
