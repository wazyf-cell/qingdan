/// 「详情」= 推进本应用自己的一个全屏页（M6B §B3，2026-10-19 改版）。
///
/// 这一屏**默认是原生正文**：作业的题干、题型、附件名由
/// `chaoxing_detail_view.dart` 抽出来自己渲染（链路见 `chaoxing_work_detail.dart`），
/// 抽不到才退回超星真实网页。早先这里是「一进来就一个 WebView」，等于把
/// 详情按钮做成了「打开外部页面」，用户要的正是别这样。
///
/// 登录态复用：WebView 的 cookie jar 是全局的，登录页种下的 cookie 这里直接
/// 就能用，**代码里不读 cookie 值、也不拼 Cookie 头**（避免进日志）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/import/chaoxing/chaoxing_links.dart';
import 'package:qingdan/import/chaoxing/chaoxing_models.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'chaoxing_answer_entry.dart';
import 'chaoxing_answer_route.dart'
    show preferredAnswerUrl, resolveAnswerUrl;
import 'chaoxing_answer_webview.dart' show AnswerWebViewBuilder;
import 'chaoxing_detail_unsupported.dart';
import 'chaoxing_detail_view.dart';
import 'chaoxing_login.dart';
import 'chaoxing_model.dart';
import '../settings/settings_model.dart';

export 'chaoxing_detail_view.dart' show ChaoxingWebViewBuilder;

/// 打开详情页；`webView` 只给测试用。
void showChaoxingDetail(BuildContext context, ChaoxingTask task,
        {ChaoxingWebViewBuilder? webView}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext _) =>
          ChaoxingDetailPage(task: task, webView: webView),
    ));

class ChaoxingDetailPage extends StatefulWidget {
  const ChaoxingDetailPage(
      {super.key, required this.task, this.webView, this.answerWebView});

  final ChaoxingTask task;
  final ChaoxingWebViewBuilder? webView;

  /// 答题页的 WebView 注入点（同样只给测试用）：不注入的话，测试里点「答题」
  /// 会去装配真实 `InAppWebView`，平台通道缺失直接抛异常，断言不了带过去的地址。
  final AnswerWebViewBuilder? answerWebView;

  @override
  State<ChaoxingDetailPage> createState() => _ChaoxingDetailPageState();
}

class _ChaoxingDetailPageState extends State<ChaoxingDetailPage> {
  /// 被重定向到登录页（`passport` / `login`）时非 null，页面内显示降级提示。
  bool _sessionLost = false;

  /// 重新登录后重建 WebView 的计数（同一个 key 不会重新加载 URL）。
  int _reloadTick = 0;

  /// 用户点了「打开网页版」后的地址；null = 还在降级说明页。
  String? _fallbackUrl;

  /// 网页当前所在的地址（加载完成时更新）。「答题」把它交给答题页，
  /// 保证答的是用户眼前这一页——整卷就在这一页上。
  String? _liveUrl;

  /// 抽正文时得到的真实整卷地址（M7.5 Q9）。有它就直进整卷链路，
  /// 不必再让答题页去壳页 `jump()` 里猜一次。
  String? _workUrl;

  /// 网页那个 WebView：按「答题」时对它探测一次，好把整卷地址交给答题页。
  /// 测试注入的占位 WebView 不产生这个对象，探测会跳过。
  InAppWebViewController? _web;

  String? get _url => detailUrlOf(widget.task);

  /// 「答题」：三档取地址，谁更准用谁。
  ///
  /// ① 抽正文时服务端已解析出的真实题目页（`_workUrl`）；
  /// ② 网页里探测到的整卷 / 同源子页面；
  /// ③ 兜底才是作业壳页（老路径，答题页还得替用户点掉 `jump()`）。
  Future<void> _openAnswer() async {
    // ① 有服务端解析出的真实题目页就不必再探测（省一次 JS 往返）。
    final String? probed =
        _workUrl == null ? await resolveAnswerUrl(_web, _liveUrl) : null;
    final String? url = preferredAnswerUrl(
      workUrl: _workUrl,
      probed: probed,
      fallback: widget.task.detailEntryUrl,
    );
    if (!mounted) return;
    showChaoxingAnswerPage(context, widget.task,
        entryUrl: url, webView: widget.answerWebView);
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    // 设置里的「显示答题入口」默认开；装配缺失（纯 UI 测试）时同样按开处理。
    final bool showAnswerEntry =
        context.watch<SettingsModel?>()?.showAnswerEntry ?? true;
    final String? url = _url;
    final String? fallback = _fallbackUrl;
    final Widget body;
    if (fallback != null) {
      body = _fallbackWeb(context, fallback);
    } else if (url == null && widget.task.detailEntryUrl == null) {
      // 既没有网页地址、也没有入口地址（课堂活动 / 缺参数的条目）：
      // 只能如实降级，见 [_unsupported]。
      body = _unsupported(context);
    } else {
      // 有入口地址时交给主体去试抽取——**抽取不需要 clazzId**，所以
      // 「拼不出网页地址」的条目也可能抽得出正文，不能在这里就判它看不了。
      body = Column(
        children: <Widget>[
          if (_sessionLost) _lostBanner(context),
          Expanded(
            child: ChaoxingDetailView(
              // 重新登录后整块重建：换 key 才会重跑一次抽取（登录前那次
              // 必然失败，不重建就永远停在「登录态已失效」那一屏）。
              key: ValueKey<int>(_reloadTick),
              task: widget.task,
              webView: widget.webView ?? _inAppWebView,
              showAnswerEntry: showAnswerEntry,
              onUrl: (String url) => _liveUrl = url,
              onWorkUrl: (String url) => _workUrl = url,
              onSessionLost: (bool lost) {
                if (lost == _sessionLost) return;
                setState(() => _sessionLost = lost);
              },
            ),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(fallback == null ? widget.task.courseName : '学习通网页版',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.panelTitle),
        actions: <Widget>[
          // M7.1：有题目页地址（或入口地址）才给答题入口；拼不出地址的条目
          // 没有可答题的页面，不给假入口。v1.0.19：设置里关掉后整颗按钮不出现。
          if (showAnswerEntry &&
              (_url != null || widget.task.detailEntryUrl != null))
            TextButton(
              key: const ValueKey<String>('detail-answer-entry'),
              onPressed: _openAnswer,
              child: const Text('答题'),
            ),
        ],
        // 副标题给作业标题留一行：课程名可能很长，挤在一起会看不出在看哪条。
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(20),
          child: Padding(
            padding: const EdgeInsets.only(left: AppDimens.s16, bottom: AppDimens.s8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(widget.task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      AppTypography.meta.copyWith(color: colors.textSecondary)),
            ),
          ),
        ),
      ),
      body: body,
    );
  }

  /// 网页版兜底：带登录态的 WebView 打开课程页 / 全局考试列表，
  /// 用户自己在页面里找到那条考试。不是「假装拼出了题目页」。
  Widget _fallbackWeb(BuildContext context, String url) {
    final AppColors colors = AppColors.of(context);
    return Column(
      children: <Widget>[
        if (_sessionLost) _lostBanner(context),
        Container(
          width: double.infinity,
          color: colors.surfaceHigh,
          padding: const EdgeInsets.fromLTRB(
              AppDimens.s16, AppDimens.s8, AppDimens.s16, AppDimens.s8),
          child: Text(
            '网页版 · 在页面里找到「${widget.task.title}」并点开',
            key: const ValueKey<String>('detail-fallback-note'),
            style: AppTypography.meta.copyWith(color: colors.textSecondary),
          ),
        ),
        Expanded(
          child: (widget.webView ?? _inAppWebView)(context, url, (Uri? uri) {
            if (uri != null) _liveUrl = uri.toString();
            final String text = uri.toString().toLowerCase();
            final bool lost =
                text.contains('passport') || text.contains('/login');
            if (lost != _sessionLost) setState(() => _sessionLost = lost);
          }),
        ),
      ],
    );
  }

  Widget _inAppWebView(
          BuildContext context, String url, ValueChanged<Uri?> onLoadStop) =>
      InAppWebView(
        key: ValueKey<int>(_reloadTick),
        initialUrlRequest: URLRequest(url: WebUri(url)),
        initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
        onWebViewCreated: (InAppWebViewController c) => _web = c,
        onLoadStop: (InAppWebViewController _, WebUri? uri) =>
            onLoadStop(uri == null ? null : Uri.tryParse(uri.toString())),
      );

  /// 拼不出地址时的降级屏；正文见 `chaoxing_detail_unsupported.dart`。
  Widget _unsupported(BuildContext context) => chaoxingUnsupportedBody(
        context,
        widget.task,
        onOpenFallback: () => setState(() => _fallbackUrl = webFallbackUrlOf(widget.task)),
      );

  Widget _lostBanner(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Container(
      width: double.infinity,
      color: colors.surfaceHigh,
      padding: const EdgeInsets.fromLTRB(
          AppDimens.s16, AppDimens.s8, AppDimens.s8, AppDimens.s8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text('登录态可能已失效',
                style: AppTypography.meta.copyWith(color: colors.overdue)),
          ),
          TextButton(
            onPressed: () => _relogin(context),
            child: const Text('重新登录'),
          ),
        ],
      ),
    );
  }

  /// 与面板那条登录路径同一条：弹登录 WebView → 导出 cookie → 存凭据库 →
  /// 刷新；成功后把本页重载一次。
  Future<void> _relogin(BuildContext context) async {
    final String? cookie = await showChaoxingLogin(context);
    if (cookie == null || !context.mounted) return;
    await context.read<ChaoxingModel>().saveCookie(cookie);
    if (!mounted) return;
    setState(() {
      _sessionLost = false;
      _reloadTick++;
    });
  }
}
