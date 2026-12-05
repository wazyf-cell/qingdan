/// 答题会话编排：选链路（单题预取 / 单题逐页 / 整卷）→ 交给对应会话跑。
///
/// 2026-12-01 拆法：控制器只判「这一页是哪一种形态」，各形态的编排放到
/// `chaoxing_answer_prefetch_run.dart` / `chaoxing_answer_single.dart` /
/// `chaoxing_answer_paper_run.dart`。原来整卷那段写在这里，加了整卷预览后
/// 单文件就守不住 300 行了。
/// UI 只读本类的结果，不碰 WebView 细节。
library;

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/answer_models.dart';

import 'chaoxing_answer_paper_run.dart';
import 'chaoxing_answer_parse.dart';
import 'chaoxing_answer_pool.dart';
import 'chaoxing_answer_prefetch.dart';
import 'chaoxing_answer_prefetch_bridge.dart';
import 'chaoxing_answer_prefetch_reader.dart';
import 'chaoxing_answer_prefetch_run.dart';
import 'chaoxing_answer_preview.dart';
import 'chaoxing_answer_single.dart';
import 'chaoxing_answer_solver.dart';
import 'chaoxing_answer_stop.dart';
import 'chaoxing_answer_types.dart';

import 'answer_review.dart' show answerSourceText;

export 'chaoxing_answer_types.dart';

class AnswerController {
  AnswerController({
    this.client,
    this.profile,
    this.apiKey = '',
    required this.bridge,
    this.bank,
    this.imageFetcher,
    this.concurrency = SolvePool.kDefaultSolveConcurrency,
    this.openReader,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// AI 通道；只查题库时可为空（此时未命中直接记失败，不发假请求）。
  final AiAnswerClient? client;
  final AiProfile? profile;
  final String apiKey;
  final AnswerPageBridge bridge;

  /// 题库（脚本源）查询；null = 未配置题库。命中即用，未命中走 AI。
  final BankLookup? bank;

  /// 把题内图片 URL 抓成 data URL；返回 null 表示取不到（跳过该图）。
  final Future<String?> Function(String url)? imageFetcher;

  /// 整卷预取的并行读取器工厂（多开隐藏 WebView）。
  /// null = 只用可见 WebView 串行读，行为与并行化之前一致。
  final Future<IndexReader?> Function(NavParams nav)? openReader;

  /// 整卷模式的求解并发上限；默认 3（见 [SolvePool.kDefaultSolveConcurrency]）。
  /// 硬顶 4：再多只会让 429 退避互相叠加。
  final int concurrency;
  final DateTime Function() _clock;

  late final AnswerSolver _solver = AnswerSolver(
    client: client,
    profile: profile,
    apiKey: apiKey,
    bank: bank,
    imageFetcher: imageFetcher,
    onSolved: _noteSource,
  );

  /// 最近一题答案的来源短名（题库名 / AI / —）。
  ///
  /// 顶栏那句「求解 12/49 · 夹具库」读它。走独立字段而不是塞进
  /// `onProgress(done, total)`：那个签名被测试逐字钉住，加第三个参数会连带
  /// 改掉三条链路的契约。
  String? _lastSource;
  String? get lastSource => _lastSource;

  void _noteSource(QuestionAnswer a) => _lastSource = answerSourceText(a);

  /// 模型请求的并发闸门；两条链路（整卷 / 单题）共用同一个上限。
  late final SolvePool _pool = SolvePool(limit: concurrency);

  /// 本轮运行的停止信号。UI 的「停止」调 [stop]，不必知道内部怎么收尾。
  final RunStopSignal stopSignal = RunStopSignal();

  /// 本轮运行的暂停闸门。只在「一题答完」的边界上生效。
  final PauseGate pauseGate = PauseGate();

  /// 停止本轮：在等的模型调用立刻放弃，已填的答案保留，未填的按题注明。
  void stop() => stopSignal.stop();

  /// 暂停：当前这一题填完就停手，不再开始下一题。
  void pause() => pauseGate.pause();

  /// 继续：从下一题接着走。
  void resume() => pauseGate.resume();

  /// 跑完整流程。`[onProgress]` 回调（已完成识别数 / 总题数）。
  ///
  /// `[beforeFill]` 是「动页面之前先给用户确认」：整卷页与预取链路都会用它，
  /// 返回 false 则一题都不填。null = 直接填（单测与无人值守场景）。
  Future<AnswerRunResult> run({
    void Function(int done, int total)? onProgress,
    Future<bool> Function(PaperPreview preview)? beforeFill,
  }) async {
    // 学习通手机版作业页一次只显示一题；桥支持单题接口且 URL 命中时走单题链路，
    // 其余情况走整卷（同一份桥也实现了整卷方法）。
    final Object candidate = bridge;
    if (candidate is SingleQuestionBridge) {
      final String? url = await candidate.currentUrl();
      if (isSinglePageUrl(url)) {
        // 预取链路先试：读得到导航参数、第 0 题换得过去才用它；
        // 任何一步不通都返回 null，原样退回逐页翻。
        if (candidate is PrefetchBridge) {
          final AnswerRunResult? fast = await runPrefetchSession(
            bridge: candidate,
            solver: _solver,
            stop: stopSignal,
            clock: _clock,
            onProgress: onProgress,
            beforeFill: beforeFill,
            openReader: openReader,
            gate: pauseGate,
          );
          if (fast != null) return fast;
        }
        return runSingleSession(
          bridge: candidate,
          solver: _solver,
          stop: stopSignal,
          clock: _clock,
          onProgress: onProgress,
          pool: _pool,
          gate: pauseGate,
        );
      }
    }
    return runPaperSession(
      bridge: bridge,
      solver: _solver,
      stop: stopSignal,
      clock: _clock,
      pool: _pool,
      onProgress: onProgress,
      beforeFill: beforeFill,
      gate: pauseGate,
    );
  }

  /// 单题重答：按快照再问一次（题库优先、AI 兜底），只算不填。
  ///
  /// 与 [run] 分开是因为「重答一道」不该重跑整轮：题库也可能换答案，
  /// 已经确认过的题没必要再动。
  Future<Answered> solveOne(QuestionSnapshot q) => _solver.solve(q);

  /// 清空已填内容（「清空重答」用）。逐题串行——保存是全局单把手，
  /// 并发清空会互相 abort。单题失败只记录，不中断其余题。
  Future<AnswerClearResult> clearAll(List<QuestionSnapshot> questions) async {
    int cleared = 0;
    final List<String> errors = <String>[];
    for (final QuestionSnapshot q in questions) {
      String? error;
      try {
        final Map<String, Object?>? res =
            AnswerSolver.decode(await bridge.clearOne(q.qid));
        if (res == null || res['ok'] != true) {
          error = '第 ${q.index} 题清空失败：${res?['detail'] ?? '页面无响应'}';
        } else {
          final Object? n = res['clicked'];
          final Object? b = res['cleared'];
          final int count = ((n is num ? n.toInt() : 0) +
              (b is num ? b.toInt() : 0));
          if (count > 0) cleared++;
        }
      } on Exception catch (e) {
        error = '第 ${q.index} 题清空异常：$e';
      }
      if (error != null) errors.add(error);
    }
    return AnswerClearResult(cleared: cleared, errors: errors);
  }
}
