/// 答题页（M7.1）：应用内 WebView 打开题目页，桌面 UA，顶部一个「开始答题」。
///
/// 不申请无障碍/悬浮窗：所有操作都在这棵 WebView 里通过 JS 完成（M7 定案）。
/// 作答后**不自动提交**——停在页面，用户自己核对、自己交卷。
library;

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/import/chaoxing/chaoxing_links.dart';
import 'package:qingdan/import/chaoxing/chaoxing_models.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'answer_summary_bar.dart';
import 'chaoxing_answer_controller.dart';
import 'chaoxing_answer_export.dart';
import 'chaoxing_answer_page_scripts.dart';
import 'chaoxing_answer_session.dart';
import 'chaoxing_web_bridge.dart';
import 'chaoxing_image_fetch.dart';
import '../settings/answer_bank_model.dart';
import '../settings/answer_profiles_model.dart';

/// 桌面 UA：学习通网页版按桌面渲染，整卷预览与 UEditor 才完整。
const String kDesktopUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

/// 测试注入点：没接插件时换成占位 Widget。
typedef AnswerWebViewBuilder = Widget Function(
    BuildContext context, String url,
    void Function(InAppWebViewController controller) onCreated);

/// 打开答题页。
void showChaoxingAnswerPage(BuildContext context, ChaoxingTask task,
        {AnswerWebViewBuilder? webView}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext _) =>
          ChaoxingAnswerPage(task: task, webView: webView),
    ));

/// 调试入口（仅 debug 版暴露）：直接对任意 URL 打开答题页。
///
/// 为什么需要它：答题链路（提取/填答/题库查询）要在**不碰真实账号**的前提下
/// 反复验收，靠的就是本地夹具页；没有这个入口，夹具页只能用真作业地址替代。
void showChaoxingAnswerPageForUrl(BuildContext context, String url) {
  final ChaoxingTask task = ChaoxingTask(
    id: 'debug',
    courseId: 'debug',
    courseName: '调试页',
    title: url,
    kind: '作业',
    ongoing: true,
    detailEntryUrl: url,
  );
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (BuildContext _) => ChaoxingAnswerPage(task: task),
  ));
}

class ChaoxingAnswerPage extends StatefulWidget {
  const ChaoxingAnswerPage({super.key, required this.task, this.webView});

  final ChaoxingTask task;
  final AnswerWebViewBuilder? webView;

  @override
  State<ChaoxingAnswerPage> createState() => _ChaoxingAnswerPageState();
}

class _ChaoxingAnswerPageState extends State<ChaoxingAnswerPage> {
  InAppWebViewController? _web;
  AnswerRunResult? _result;
  bool _running = false;
  int _done = 0;
  int _total = 0;
  String? _note;

  String? get _url => widget.task.detailEntryUrl ?? detailUrlOf(widget.task);

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final String? url = _url;
    return Scaffold(
      appBar: AppBar(
        title: Text('答题 · ${widget.task.title}',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          if (_result != null && !_running && _result!.questions.isNotEmpty)
            TextButton(
              key: const ValueKey<String>('answer-clear'),
              onPressed: _clearAndRestart,
              child: const Text('清空重答'),
            ),
          TextButton(
            key: const ValueKey<String>('answer-start'),
            onPressed: _running || url == null ? null : _start,
            child: Text(_running ? '$_done/$_total' : '开始答题'),
          ),
        ],
      ),
      body: url == null
          ? Center(
              child: Text('这条${widget.task.kind}没有可答题的题目页',
                  style: AppTypography.meta
                      .copyWith(color: colors.textSecondary)),
            )
          : Column(
              children: <Widget>[
                if (_running)
                  LinearProgressIndicator(
                    key: const ValueKey<String>('answer-progress'),
                    value: _total == 0 ? null : _done / _total,
                  ),
                if (_note != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppDimens.s12, vertical: AppDimens.s4),
                    child: Text(_note!,
                        key: const ValueKey<String>('answer-note'),
                        style: AppTypography.meta
                            .copyWith(color: colors.textSecondary)),
                  ),
                if (_result != null)
                  AnswerSummaryBar(
                    result: _result!,
                    onReveal: _reveal,
                    onExport: _export,
                  ),
                Expanded(
                  child: (widget.webView ?? _defaultWebView)(context, url,
                      (InAppWebViewController c) => _web = c),
                ),
              ],
            ),
    );
  }

  Widget _defaultWebView(BuildContext context, String url,
          void Function(InAppWebViewController) onCreated) =>
      InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(url)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          userAgent: kDesktopUserAgent,
        ),
        onWebViewCreated: (InAppWebViewController c) => onCreated(c),
      );

  Future<void> _start() async {
    final AnswerController? controller = await _makeController();
    if (controller == null) return;
    setState(() {
      _running = true;
      _result = null;
      _note = '正在识别题目…';
      _done = 0;
      _total = 0;
    });
    try {
      final AnswerRunResult result = await controller.run(
        onProgress: (int done, int total) {
          if (!mounted) return;
          setState(() {
            _done = done;
            _total = total;
            _note = '正在作答 $done/$total…';
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _running = false;
        _result = result;
        if (result.questions.isEmpty) {
          _note = '没识别到题目：确认当前停在整卷预览页，再点「开始答题」';
        } else if (result.fillErrors.isEmpty) {
          _note = '已填完，请逐题核对后自己提交';
        } else {
          _note = '有 ${result.fillErrors.length} 题填写失败，见逐题列表';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _note = '作答中断：$e';
      });
    }
  }

  /// 装配一次答题会话；缺配置时提示并返回 null。
  Future<AnswerController?> _makeController() async {
    final InAppWebViewController? web = _web;
    if (web == null) return null;
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: context.read<AnswerProfilesModel>(),
      banks: context.read<AnswerBankModel>(),
      bridge: ChaoxingWebViewBridge(web),
      imageFetcher: fetchImageAsDataUrl,
      onBankError: (String error) => _toast('题库不可用（$error），其余题交给 AI'),
    );
    final String? message = setup.message;
    if (message != null) _toast(message);
    return setup.controller;
  }

  /// 清空重答：先按页面自己的 toggle / UEditor 把已填内容清掉，再整轮重跑。
  Future<void> _clearAndRestart() async {
    final AnswerRunResult? result = _result;
    if (result == null || _running) return;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('清空重答？'),
        content: const Text('会把当前页面上已填的答案按页面自己的逻辑取消，然后重新作答。'
            '不会提交。'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('清空并重答')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final AnswerController? controller = await _makeController();
    if (controller == null) return;
    setState(() {
      _running = true;
      _done = 0;
      _total = result.questions.length;
      _note = '正在清空已填答案…';
    });
    final AnswerClearResult cleared = await controller.clearAll(result.questions);
    if (!mounted) return;
    if (cleared.hasErrors) {
      setState(() {
        _running = false;
        _note = cleared.errors.first;
      });
      return;
    }
    setState(() => _running = false);
    await _start();
  }

  Future<void> _reveal(QuestionSnapshot q) async {
    final InAppWebViewController? web = _web;
    if (web == null) return;
    await web.callAsyncJavaScript(
      functionBody: kRevealQuestionJs,
      arguments: <String, dynamic>{'argsQid': q.qid, 'argsScope': q.scope},
    );
  }

  Future<void> _export() async {
    final AnswerRunResult? result = _result;
    final InAppWebViewController? web = _web;
    if (result == null) return;
    try {
      final Object? html =
          await web?.evaluateJavascript(source: 'document.documentElement.outerHTML');
      final String path = await exportAnswerDiagnostic(
        html: html?.toString() ?? '',
        result: result,
      );
      _toast('诊断包已保存：$path');
    } catch (e) {
      _toast('导出失败：$e');
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
  }
}
