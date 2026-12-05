/// 答题页（M7.1）：应用内 WebView 打开题目页，进页即自动开跑（M7.5 Q1）。
/// 不申请无障碍/悬浮窗：全部操作走这棵 WebView 里的 JS；作答后**不自动提交**。
///
/// 本文件只留「装配 WebView + 路由判定换地址」；开跑 / 暂停 / 重答 / 导出那一
/// 整组动作在 `answer_page_actions.dart`（同一个 part），否则单文件守不住 300 行。
library;

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/import/chaoxing/chaoxing_links.dart';
import 'package:qingdan/import/chaoxing/chaoxing_models.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'answer_autostart.dart';
import 'answer_page_tools.dart';
import 'answer_paper_meta.dart';
import 'answer_stage_progress.dart';
import 'answer_summary_bar.dart';
import 'chaoxing_answer_appbar.dart';
import 'chaoxing_answer_controller.dart';
import 'chaoxing_answer_note.dart';
import 'chaoxing_answer_page_log.dart';
import 'chaoxing_answer_prefetch_bridge.dart';
import 'chaoxing_answer_prefetch_reader.dart';
import 'chaoxing_answer_preview.dart';
import 'chaoxing_answer_reanswer.dart';
import 'chaoxing_answer_restart.dart';
import 'chaoxing_answer_route.dart';
import 'chaoxing_answer_session.dart';
import 'chaoxing_answer_walk.dart';
import 'chaoxing_answer_webview.dart';
import 'chaoxing_image_fetch.dart';
import '../settings/answer_bank_model.dart';
import '../settings/answer_profiles_model.dart';

part 'answer_page_actions.dart';
part 'answer_page_walk.dart';

/// 进页自动开跑；`--dart-define=answerAutostart=0` 可关掉。
const bool kAnswerAutostart =
    bool.fromEnvironment('answerAutostart', defaultValue: true);

class ChaoxingAnswerPage extends StatefulWidget {
  const ChaoxingAnswerPage(
      {super.key, required this.task, this.webView, this.entryUrl});

  final ChaoxingTask task;
  final AnswerWebViewBuilder? webView;

  /// 从详情页带过来的「用户正在看的那一页」地址：那页往往就是整张卷子
  /// （题一次渲染完），而任务入口地址（`detailEntryUrl`）进的是手机壳
  /// 「待重做」、一路走到单题链路。有这一页就用这一页。
  final String? entryUrl;

  @override
  State<ChaoxingAnswerPage> createState() => _ChaoxingAnswerPageState();
}

class _ChaoxingAnswerPageState extends State<ChaoxingAnswerPage>
    with _AnswerPageActions, _AnswerPageWalk {
  @override
  InAppWebViewController? web;

  /// 双路径判定：先试电脑版整卷，不行回退单题（见 chaoxing_answer_route.dart）。
  @override
  final AnswerRouteGate gate = AnswerRouteGate();

  /// 判定后要换的地址；null 表示还用作业详情页给的入口。
  String? _loadUrl;

  @override
  String? get loadUrl => _loadUrl;
  @override
  set loadUrl(String? value) => _loadUrl = value;

  @override
  final AnswerPageLog pageLog = AnswerPageLog(); // 页面留档，随诊断包导出

  /// 自动开跑只允许一次：用户停止 / 取消预览后再进页面不再自己开。
  bool _autoStarted = false;

  String? get _url =>
      widget.entryUrl ?? widget.task.detailEntryUrl ?? detailUrlOf(widget.task);

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final String? url = _loadUrl ?? _url;
    return Scaffold(
      appBar: AnswerAppBar(
        title: '答题 · ${widget.task.title}',
        running: _running,
        canStart: url != null,
        done: _done,
        total: _total,
        result: _result,
        paused: _paused,
        filling: _filling,
        previewing: _previewing,
        sourceLabel: _source,
        onStart: start,
        onStop: stop,
        onPause: pause,
        onResume: resume,
        onRetryDesktop: gate.canRetryDesktop ? () => retryDesktop(url) : null,
        onClearAndRestart: clearAndRestart,
      ),
      body: url == null
          ? Center(
              child: Text('这条${widget.task.kind}没有可答题的题目页',
                  style: AppTypography.meta.copyWith(color: colors.textSecondary)),
            )
          : Column(
              children: <Widget>[
                if (_running || _note != null)
                  AnswerStageProgress(
                    running: _running,
                    done: _done,
                    total: _total,
                    note: _note,
                    filled: _result?.filledSomething ?? false,
                    filling: _filling,
                  ),
                if (_result != null)
                  AnswerSummaryBar(
                    result: _result!,
                    onReveal: reveal,
                    onExport: export,
                    onWalk: () => _walkTo(1),
                    onReanswer: reanswer,
                  ),
                Expanded(
                  child: KeyedSubtree(
                    key: ValueKey<String>(url),
                    child: _buildWeb(url),
                  ),
                ),
              ],
            ),
    );
  }

  /// 装配 WebView；自定义 builder 只给测试用，不参与双路径判定。
  Widget _buildWeb(String url) {
    void created(InAppWebViewController c) => web = c;
    return widget.webView != null
        ? widget.webView!(context, url, created)
        : buildAnswerWebView(context, url, created, onPageFinished: _onPageFinished);
  }

  /// 每次加载完判定一次：能走整卷就走整卷，走不通换回单题页。
  Future<void> _onPageFinished(
      InAppWebViewController c, String? loadedUrl) async {
    await captureAnswerPage(c, loadedUrl, pageLog);
    final (RouteStep step, String? next) = await gate.onLoaded(c, loadedUrl);
    if (!mounted) return;
    // 开跑后每翻一页都会走到这里：此时 note 归作答进度（「正在作答 n/m…」），
    // 不能被路由判定那句结论顶掉（2026-12-02 真机：填到一半又变回
    // 「电脑版整卷不可用…」，看着像卡住了）。
    if (!_running && !_walking && gate.note != null && gate.note != _note) {
      setState(() => _note = gate.note);
    }
    if (step != RouteStep.none && next != null) {
      setState(() => _loadUrl = next);
      return;
    }
    // 路由判定落地（不再换页）才自动开跑：否则会在跳转途中对着旧页面提题。
    _scheduleAutostart();
  }

  /// 进页自动开跑一次（M7.5 Q1）。整卷 / 预取的预览确认仍是唯一防误填闸门。
  void _scheduleAutostart() {
    // 判定在 answer_autostart.dart：这里的顺序（先判条件、再置位）不要改，
    // 否则「取消预览后又自己开一次」就会回来。
    if (!shouldAutostart(
      enabled: kAnswerAutostart,
      autoStarted: _autoStarted,
      running: _running,
      walking: _walking,
      hasUrl: _url != null || _loadUrl != null,
    )) {
      return;
    }
    _autoStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_running) start();
    });
  }
}
