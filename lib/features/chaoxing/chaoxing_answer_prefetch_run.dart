/// 整卷预取 + 批量作答（M7.4）：先按题号直达把全卷读一遍，再一次问十题，
/// 最后逐页回填。
///
/// 三段分开是**被页面机制逼出来的**，不是设计洁癖：
///
///  - **读**可以 `loadUrl(index=n)` 直达（2026-12-01 实验，41/41 一致）；
///  - **写**不行。页面把「保存当前题」做进了「下一题」按钮的
///    `getTheNextQuestion → submitForm(true, cb)` 里——直接 `loadUrl` 跳页，
///    隐藏域虽然被填了，服务端从没收到，翻过去答案就没了。所以回填阶段
///    必须仍然一页一页点「下一题」，让页面自己落库。
///  - **问**与页面无关，可以任意批量：十题一次请求，省掉九次固定开销。
///
/// 收益从哪来：原来每题是「加载 1.5–3s + 问模型 2–5s」，两段串行；
/// 预取后「读」与「问」都离开了逐题序列，回填时页面里已经有答案，
/// 单页只剩「填 + 翻」。
///
/// 预取不通（读参数失败 / 某页换不过去）时返回 null，调用方原样退回
/// [runSingleSession]，不硬凑。
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:qingdan/domain/answer_batch_prompts.dart';
import 'package:qingdan/domain/answer_models.dart';

import 'answer_review.dart';
import 'chaoxing_answer_parse.dart';
import 'chaoxing_answer_prefetch.dart';
import 'chaoxing_answer_prefetch_bridge.dart';
import 'chaoxing_answer_prefetch_progress.dart';
import 'chaoxing_answer_prefetch_reader.dart';
import 'chaoxing_answer_prefetch_result.dart';
import 'chaoxing_answer_preview.dart';
import 'chaoxing_answer_single_io.dart';
import 'chaoxing_answer_solver.dart';
import 'chaoxing_answer_stop.dart';
import 'chaoxing_answer_types.dart';

// 旧的 `import 'chaoxing_answer_prefetch_run.dart'` 拿 pagesSolvedThrough 照常可用。
export 'chaoxing_answer_prefetch_progress.dart' show pagesSolvedThrough;

/// 跑一轮「预取 → 批量问 → 逐页回填」。
///
/// 返回 null 表示这条路走不通（参数读不到 / 第 0 题就换不过去），
/// 调用方据此退回逐页翻的单题链路。
///
/// [openReader] 给一组隐藏 WebView 并行读（见 `chaoxing_answer_prefetch_reader.dart`）。
/// 传 null 或起不来时，整段读仍走可见 WebView 的串行 [PrefetchBridge.loadIndex]，
/// 行为与并行化之前完全一致。
Future<AnswerRunResult?> runPrefetchSession({
  required PrefetchBridge bridge,
  required AnswerSolver solver,
  required RunStopSignal stop,
  required DateTime Function() clock,
  void Function(int done, int total)? onProgress,
  /// 填之前把整卷摆给用户看；返回 false = 取消，一题都不填。
  /// 传 null 就直接填（单测与无人值守场景）。
  Future<bool> Function(PaperPreview preview)? beforeFill,
  Future<IndexReader?> Function(NavParams nav)? openReader,
  /// 暂停闸门：每题填完之后才生效，绝不填一半停住。
  PauseGate? gate,
}) async {
  final DateTime startedAt = clock();
  final NavParams? nav = await bridge.readNav();
  if (nav == null || nav.total <= 0) {
    debugPrint('[prefetch] 读不到导航参数，退回逐页翻');
    return null;
  }
  final int total = nav.total;
  debugPrint('[prefetch] total=$total index=${nav.index}');
  onProgress?.call(0, total);

  // ---- ① 读：按题号直达，把每一页的题目收上来 ----------------------------
  final List<SinglePageData> paper = await readPaper(
        bridge: bridge,
        nav: nav,
        stop: stop,
        openReader: openReader,
      ) ??
      const <SinglePageData>[];
  if (paper.isEmpty) return null;
  final int covered = paper.length;
  // 简答题的 qid 随结果带出去：单题重答时页面已经翻走，拿不到各页的
  // `SinglePageData`，只能靠结果自带的这一份判断该不该合并进一个文本框。
  final Set<String> essayQids = <String>{
    for (final SinglePageData p in paper)
      for (final QuestionSnapshot q in p.questions)
        if (p.isEssay(q)) q.qid,
  };

  // ---- ② 问：十题一次请求；漏题的由 solver 自己逐题降级 --------------------
  final List<QuestionSnapshot> all = <QuestionSnapshot>[
    for (final SinglePageData p in paper) ...p.questions,
  ];
  final List<Answered> solved = <Answered>[];
  for (int s = 0; s < all.length; s += kAnswerBatchSize) {
    if (stop.stopped) break;
    final int e = math.min(s + kAnswerBatchSize, all.length);
    final List<Answered>? got =
        await stop.race(solver.solveBatch(all.sublist(s, e)));
    if (got == null) break;
    solved.addAll(got);
    // 求解阶段也要报进度：这一批问完，有几页的题全拿到答案了。
    // 以前这一段一格都不报（界面停在「求解 0/49」），2026-12-02 真机上 50 题
    // 批量问了 4 分 19 秒，全程看着像卡死。
    onProgress?.call(pagesSolvedThrough(paper, solved.length), total);
    debugPrint('[prefetch] 已问 ${solved.length}/${all.length}');
  }

  // ---- ③ 填：回到第 1 题，填一页点一次「下一题」让页面自己落库 --------------
  //
  // 求解途中点了「停止」：页面还没动过，也**不要**再回第 1 题（`loadIndex(0)`
  // 会真的翻页）。直接按停止收口：算出来的标「已停止，未填写」，
  // 没算到的标「已停止，未作答」。真机 2026-12-05：停止后仍摆预览，
  // 确认了却 0 题落库。
  if (stop.stopped) {
    return prefetchStoppedResult(
      all: all,
      solved: solved,
      total: total,
      essayQids: essayQids,
      startedAt: startedAt,
      finishedAt: clock(),
    );
  }

  // 填之前先把整卷摆出来：这一步之前页面一题都没动，取消是干净的。
  if (beforeFill != null) {
    final PaperPreview preview =
        PaperPreview.of(paper, solved, total: total);
    final bool go = await beforeFill(preview);
    if (!go) {
      // 预览里按「停止」也会走到这里（面板被信号弹掉）；那种收尾算停止，
      // 不算取消，否则顶栏明明按的是停止，汇总条却写「已取消」。
      if (stop.stopped) {
        debugPrint('[prefetch] 预览期间停止，页面未改动');
        return prefetchStoppedResult(
          all: all,
          solved: solved,
          total: total,
          essayQids: essayQids,
          startedAt: startedAt,
          finishedAt: clock(),
        );
      }
      debugPrint('[prefetch] 用户取消，页面未改动');
      return prefetchCanceledResult(
        all: all,
        solved: solved,
        total: total,
        essayQids: essayQids,
        startedAt: startedAt,
        finishedAt: clock(),
      );
    }
  }
  SinglePageData? page = await bridge.loadIndex(0);
  if (page == null) return null;

  // 答案先按 `qid|scope` 记账，最后再按 `all` 的顺序铺成列表。
  // 直接在填写循环里 append 会让结果与 `questions` 错位：识别失败的页没有行，
  // 停止在半页时后面几题也没有行，逐题明细（按位置取快照）就会张冠李戴。
  final Map<String, QuestionAnswer> filledByKey = <String, QuestionAnswer>{};
  String keyOf(QuestionSnapshot q) => '${q.qid}|${q.scope}';
  final List<String> errors = <String>[];
  final Map<int, bool> pageOk = <int, bool>{};
  final Map<int, bool> pageLow = <int, bool>{};
  final Set<int> answeredNums = <int>{};
  int done = 0;
  bool stopped = false;
  int cursor = 0;

  for (int i = 0; i < covered; i++) {
    if (stop.stopped) {
      stopped = true;
      break;
    }
    final SinglePageData data = paper[i];
    final int number = data.current > 0 ? data.current : i + 1;
    bool ok = data.questions.isNotEmpty;
    bool low = false;
    if (data.questions.isEmpty) {
      errors.add('第 $number 题：没识别到题目');
    }
    for (final QuestionSnapshot q in data.questions) {
      final QuestionAnswer? a = cursor < solved.length ? solved[cursor].answer : null;
      cursor++;
      if (a == null) {
        ok = false;
        errors.add('第 $number 题：没有答案（批量未覆盖）');
        filledByKey[keyOf(q)] = QuestionAnswer.failure(
            number, q.qid, '没有答案（批量未覆盖）',
            source: AnswerSourceKind.none);
        continue;
      }
      if (a.isFailure) {
        ok = false;
        errors.add('第 $number 题：${a.error}');
        filledByKey[keyOf(q)] = a;
        continue;
      }
      final String? err = await fillSingle(bridge, q, a, essay: data.isEssay(q));
      if (err != null) {
        ok = false;
        errors.add('第 $number 题：$err');
        filledByKey[keyOf(q)] = a.withError(err);
      } else {
        // 判据统一在 answer_review.dart：低置信度，或主观题不是题库命中。
        if (needsReview(q, a)) low = true;
        filledByKey[keyOf(q)] = a;
      }
    }
    pageOk[number] = ok;
    pageLow[number] = low;
    if (ok) {
      answeredNums.add(number);
      done++;
      onProgress?.call(done, total);
    }
    // 最后一页填完就收尾：再等暂停闸门会让整轮卡在「全部填完但还在等」。
    if (i == covered - 1) break;
    // 暂停只停在这里：这一页已经填完，翻下一页之前先等。
    if (gate != null) await stop.race(gate.wait());
    if (stop.stopped) break;
    final SinglePageData? next = await advanceSingle(
      bridge: bridge,
      stop: stop,
      page: page ?? data,
      answered: answeredNums.toList(),
      total: total,
    );
    if (next == null) {
      errors.add('第 $number 题：无法前进（下一题与答题卡都没生效）');
      break;
    }
    page = next;
  }
  if (stop.stopped) stopped = true;

  // ---- ④ 汇总：口径与逐页翻那条链路完全一致 -------------------------------
  final int succeeded = pageOk.entries
      .where((MapEntry<int, bool> e) => e.value && !(pageLow[e.key] ?? false))
      .length;
  final int pending = pageOk.entries
      .where((MapEntry<int, bool> e) => e.value && (pageLow[e.key] ?? false))
      .length;
  final int failed = total - succeeded - pending;
  final List<int> missing = <int>[
    for (int n = 1; n <= total; n++)
      if (!pageOk.containsKey(n)) n,
  ];
  final String skipWhy = stopped ? '已停止，未作答' : '未作答';
  if (missing.isNotEmpty) {
    errors.add('${missingRangeLabel(missing)}：$skipWhy');
  }
  // 按 `all` 的顺序铺答案：每道题都有一行，没填上的标失败。这样
  // `answers[i]` 与 `questions[i]`、逐题明细里的 `snapshotAt(i)` 才对齐。
  final List<QuestionAnswer> answers = <QuestionAnswer>[
    for (final QuestionSnapshot q in all)
      filledByKey[keyOf(q)] ??
          QuestionAnswer.failure(q.index, q.qid, skipWhy,
              source: AnswerSourceKind.none),
    // 整页没取到的，按页补一行（快照本就不存在，只有题号）。已经读出来的页
    // 不补：那几页的题在 `all` 里各有一行，再补就成了「一题两行」。
    for (final int n in missing)
      if (!all.any((QuestionSnapshot q) => q.index == n))
        QuestionAnswer.failure(n, '', skipWhy, source: AnswerSourceKind.none),
  ];
  int inTok = 0;
  int outTok = 0;
  for (final Answered a in solved) {
    inTok += a.inputTokens;
    outTok += a.outputTokens;
  }

  return AnswerRunResult(
    questions: all,
    answers: answers,
    summary: AnswerSessionSummary(
      total: total,
      succeeded: succeeded,
      pending: pending,
      failed: failed < 0 ? 0 : failed,
      inputTokens: inTok,
      outputTokens: outTok,
      startedAt: startedAt,
      finishedAt: clock(),
    ),
    fillErrors: errors,
    stopped: stopped,
    singleMode: true,
    essayQids: essayQids,
  );
}

// 进度尺子与两个「没填」出口已拆到：
//  - `chaoxing_answer_prefetch_progress.dart`（pagesSolvedThrough，本文件重新 export）
//  - `chaoxing_answer_prefetch_result.dart`（停止 / 取消）
