/// 教务系统课表页抓取（架构移植，非代码拷贝）。
///
/// **来源声明**（AGENTS.md 禁止事项）：思路取自 WakeUp 课程表反编译产物
/// `F:\Code\APK-MCP\3-Wakeup\Gradle\app\src\main\java\com\suda\net\schedule_import\`
/// ——`WebViewLoginFragment.java:621`（`getPageHtml` 递归抓 iframe/frame 的
/// innerHTML）与 `:1139`（把渲染后的 DOM 回传给解析层）。这里只借「用户在
/// WebView 里自己登录 → 把当前页渲染后的 HTML 取回来」这一步，未拷贝其 Java
/// 代码，也不引入它的任何第三方库。
///
/// 为什么先落盘而不是直接解析：强智（`/jsxsd/`）课表页的真实表格结构还没拿到
/// 过样本，凭空气写解析器就是猜。抓到样本后，解析器按 WakeUp 的 `qz` 系
/// （`schedule_parser/parser/base/OooOOO0.java:309` 等）逐格对齐再补。
///
/// 登录态（2026-12-08 补）：抓取页原来每次固定开学校主页，用户要把
/// 「学校主页 → 教务入口 → 培养管理 → 我的课表」重走一遍。现在改成
/// **从上一次抓成功的页面直接打开**（[loadJiaowuStartUrl]），会话由 WebView
/// 自己的 cookie 存储带着走；落到登录页才提示，登录完自动回跳到原页面
/// （[looksLikeJiaowuLogin]）。判据只读页面 DOM，不探测也不请求任何接口。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import 'package:qingdan/import/course/schedule_file.dart';
import 'package:qingdan/import/jiaowu/jiaowu_qz.dart';
import 'package:qingdan/import/jiaowu/jiaowu_session.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_typography.dart';

/// 递归取当前文档 HTML；跨域 iframe 取不到时留下标记，不静默丢。
const String _kHarvestJs = '''
(function () {
  function walk(doc) {
    var out = '';
    try { out += (doc && doc.body) ? doc.body.innerHTML : ''; } catch (e) {}
    var frames = doc ? doc.querySelectorAll('iframe,frame') : [];
    for (var i = 0; i < frames.length; i++) {
      try {
        var d = frames[i].contentDocument;
        if (d) { out += '\\n<!--FRAME ' + frames[i].src + '-->\\n' + walk(d); }
      } catch (e) {
        out += '\\n<!--FRAME-BLOCKED ' + frames[i].src + '-->\\n';
      }
    }
    return out;
  }
  return JSON.stringify({url: location.href, title: document.title,
                         html: walk(document)});
})()
''';

/// 页面自身的登录信号：标题 + 有没有密码框。只读当前文档的 DOM，不发请求。
const String _kProbeJs = '''
(function () {
  return JSON.stringify({
    title: document.title || '',
    hasPassword: !!document.querySelector('input[type="password"]')
  });
})()
''';

Future<ScheduleTable?> showJiaowuCapture(BuildContext context) =>
    Navigator.of(context).push<ScheduleTable>(MaterialPageRoute<ScheduleTable>(
        builder: (BuildContext _) => const JiaowuCapturePage()));

class JiaowuCapturePage extends StatefulWidget {
  const JiaowuCapturePage({super.key});

  @override
  State<JiaowuCapturePage> createState() => _JiaowuCapturePageState();
}

class _JiaowuCapturePageState extends State<JiaowuCapturePage> {
  final TextEditingController _url =
      TextEditingController(text: kJiaowuEntryUrl);

  /// 地址栏获得焦点时不要被页面加载改写，否则用户打字打到一半被清掉。
  final FocusNode _urlFocus = FocusNode();
  InAppWebViewController? _controller;

  /// null = 还没读到上次落点。读到之前不挂 WebView：先开学校主页再甩到课表页
  /// 会多一次跳转，用户看到的是「页面自己乱跳」。
  String? _startUrl;
  String _currentUrl = kJiaowuEntryUrl;

  /// 登录页上记下的回跳目标（只在「从记住的课表页被弹回登录」时设置）。
  String? _returnTarget;
  bool _onLoginPage = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final String start = await loadJiaowuStartUrl();
    if (!mounted) return;
    setState(() {
      _startUrl = start;
      _currentUrl = start;
      _url.text = start;
    });
  }

  @override
  void dispose() {
    _url.dispose();
    _urlFocus.dispose();
    super.dispose();
  }

  /// 提示跟着页面状态走：落到登录页时说清「登录后会自动回去」。
  String get _hint => _onLoginPage
      ? '教务已退出登录。在这一页登录后，会自动回到上次的课表页。'
      : '在这个页面里登录教务系统，导航到「学生课表」页，再点右上「抓当前页」。';

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('从教务系统抓取'),
        actions: <Widget>[
          IconButton(
            tooltip: '抓当前页',
            icon: Icon(Icons.download, color: colors.textSecondary),
            onPressed: _busy ? null : _capture,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _url,
                    focusNode: _urlFocus,
                    style: AppTypography.meta,
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                          horizontal: 8, vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                    onPressed: _goto, child: const Text('前往')),
              ],
            ),
          ),
        ),
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_hint,
                style:
                    AppTypography.meta.copyWith(color: colors.textSecondary)),
          ),
          Expanded(
            child: _startUrl == null
                ? const Center(child: CircularProgressIndicator())
                : InAppWebView(
                    initialUrlRequest: URLRequest(url: WebUri(_startUrl!)),
                    initialSettings:
                        InAppWebViewSettings(javaScriptEnabled: true),
                    onWebViewCreated: (InAppWebViewController c) =>
                        _controller = c,
                    onLoadStop: _afterLoad,
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _goto() async {
    final String url = _url.text.trim();
    if (url.isEmpty) return;
    await _controller?.loadUrl(
        urlRequest: URLRequest(
            url: WebUri(url.startsWith('http') ? url : 'http://$url')));
  }

  /// 每次加载完探一次页面自身信号，据此判断登录态并决定要不要回跳。
  ///
  /// 只读当前文档 DOM，不请求任何接口——登录态的真伪仍由页面自己决定。
  Future<void> _afterLoad(
      InAppWebViewController controller, WebUri? uri) async {
    final String url = uri?.toString() ?? _currentUrl;
    String title = '';
    bool hasPassword = false;
    try {
      final Object? raw = await controller.evaluateJavascript(source: _kProbeJs);
      if (raw is String) {
        final Map<String, Object?> m =
            (jsonDecode(raw) as Map<Object?, Object?>).cast<String, Object?>();
        title = (m['title'] as String?) ?? '';
        hasPassword = m['hasPassword'] == true;
      }
    } catch (e) {
      // 探测失败不影响抓取：只是拿不到标题/密码框，按 URL 判。
      debugPrint('教务页探测失败：$e');
    }
    if (!mounted) return;
    final bool login = looksLikeJiaowuLogin(
        url: url, title: title, hasPasswordField: hasPassword);
    final bool wasLogin = _onLoginPage;
    final String? target =
        (!login && _returnTarget != null && _returnTarget != url)
            ? _returnTarget
            : null;
    setState(() {
      _currentUrl = url;
      if (!_urlFocus.hasFocus) _url.text = url;
      _onLoginPage = login;
      // 只在「打开的是记住的课表页，却被弹到登录页」时才自动回跳。首次使用从
      // 学校主页出发时用户可以自己导航，回跳会把他的导航原地撤销。
      if (login && _startUrl != kJiaowuEntryUrl) {
        _returnTarget ??= _startUrl;
      }
    });
    if (target != null) {
      _returnTarget = null;
      await controller.loadUrl(urlRequest: URLRequest(url: WebUri(target)));
    }
    // 刚登录完的这一页：cookie 已经有效，存下来供「自动更新课表」复用。
    if (!login && wasLogin) await _saveCredentials(controller, url);
  }

  /// 把 WebView 里的教务 cookie 与 UA 存进系统凭据库。
  ///
  /// 只存 cookie 不存账号密码：登录永远由用户在页面里自己做。存 UA 是为了后台
  /// 请求时请求头形态与浏览器一致（Dart 默认 UA 会自报脚本）。
  Future<void> _saveCredentials(
      InAppWebViewController controller, String url) async {
    try {
      final List<Cookie> cookies =
          await CookieManager().getCookies(url: WebUri(url));
      if (cookies.isEmpty) return;
      final String cookie = cookies
          .map((Cookie c) => '${c.name}=${c.value}')
          .join('; ');
      final Object? ua =
          await controller.evaluateJavascript(source: 'navigator.userAgent');
      await saveJiaowuSession(
          cookie: cookie, userAgent: ua is String ? ua : '');
    } catch (e) {
      // 存不下只影响后台更新，不影响这次抓取。
      debugPrint('教务凭据保存失败：$e');
    }
  }

  Future<void> _capture() async {
    setState(() => _busy = true);
    final NavigatorState nav = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final Object? raw =
          await _controller?.evaluateJavascript(source: _kHarvestJs);
      final Map<String, Object?> doc =
          (jsonDecode(raw as String) as Map<Object?, Object?>).cast();
      final String html = doc['html'] as String;
      final Directory dir = await getApplicationDocumentsDirectory();
      final File file = File(
          '${dir.path}/jiaowu_${DateTime.now().millisecondsSinceEpoch}.html');
      await file.writeAsString(html); // 留样：解析不对时回来对结构
      final ScheduleTable table = parseQzTimetable(html);
      if (table.isEmpty) {
        messenger.showSnackBar(SnackBar(
            content: Text('这一页里没有课表表格，已在教务系统里导航到「学生课表」页吗？'
                '（原文已存 ${file.path.split('/').last}）')));
        return;
      }
      // 抓成功才记落点：失败时那一页多半不是课表页，记下来下次会开错地方。
      await saveJiaowuLastUrl(_currentUrl);
      final InAppWebViewController? c = _controller;
      if (c != null) await _saveCredentials(c, _currentUrl);
      nav.pop(table);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('抓取失败：$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
