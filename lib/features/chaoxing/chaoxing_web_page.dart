/// 学习通「网页版」容器：应用内 WebView，复用全局 cookie jar 的登录态。
///
/// 为什么不交给系统浏览器（`SystemIntents.openUrl`）：登录态存在 WebView 的
/// `CookieManager` 里，系统浏览器是另一套 cookie 库，交出去等于要用户再登一次。
///
/// 与 `chaoxing_detail_page.dart` 的网页版兜底分支的区别：那一屏是「某一门课的
/// 中间页」，标题与提示都绑在具体条目上；这一屏是**从设置直接进来的通用入口**，
/// 没有 task 可绑，所以要自己带标题栏、返回与刷新。
library;

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'package:qingdan/import/chaoxing/chaoxing_links.dart';
import 'package:qingdan/theme/app_typography.dart';

/// 打开网页版的启动器；widget 测试替换它（真实 WebView 在测试环境会抛
/// `MissingPluginException`）。与 `chaoxing_actions.dart` 的注入点同一写法。
typedef ChaoxingWebLauncher = void Function(BuildContext context);

ChaoxingWebLauncher chaoxingWebLauncher = showChaoxingWeb;

/// 推进「学习通网页版」页。
void showChaoxingWeb(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext _) => const ChaoxingWebPage(),
    ));

/// 通用网页版页；`initialUrl` 只给测试与将来的深链用。
class ChaoxingWebPage extends StatefulWidget {
  const ChaoxingWebPage({super.key, this.initialUrl = kChaoxingWebHomeUrl});

  final String initialUrl;

  @override
  State<ChaoxingWebPage> createState() => _ChaoxingWebPageState();
}

class _ChaoxingWebPageState extends State<ChaoxingWebPage> {
  /// 刷新与「回到入口」都要拿到控制器；`onWebViewCreated` 之前是 null。
  InAppWebViewController? _controller;

  /// 首次加载失败（离线 / DNS 挂）时显示的降级提示，不是白屏。
  bool _failed = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('学习通网页版',
            style: AppTypography.panelTitle, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('cx-web-home'),
            tooltip: '回到首页',
            icon: const Icon(Icons.home_outlined, size: 20),
            onPressed: () {
              setState(() => _failed = false);
              _controller?.loadUrl(urlRequest: URLRequest(
                  url: WebUri(widget.initialUrl)));
            },
          ),
          IconButton(
            key: const ValueKey<String>('cx-web-reload'),
            tooltip: '刷新',
            icon: const Icon(Icons.refresh, size: 20),
            onPressed: () {
              setState(() => _failed = false);
              _controller?.reload();
            },
          ),
        ],
      ),
      body: _failed
          ? _failureHint(context)
          : InAppWebView(
              initialUrlRequest:
                  URLRequest(url: WebUri(widget.initialUrl)),
              initialSettings:
                  InAppWebViewSettings(javaScriptEnabled: true),
              onWebViewCreated: (InAppWebViewController c) => _controller = c,
              onReceivedError: (_, WebResourceRequest req, _) {
                // 只有主文档失败才算「打不开」；子资源（图/样式）失败不打断。
                if (req.isForMainFrame == true && !_failed) {
                  setState(() => _failed = true);
                }
              },
            ),
    );
  }

  Widget _failureHint(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.cloud_off, size: 36),
            const SizedBox(height: 12),
            const Text('打不开学习通网页版', style: AppTypography.body),
            const SizedBox(height: 6),
            const Text('检查网络后点右上角刷新重试', style: AppTypography.meta),
          ],
        ),
      ),
    );
  }
}
