/// 单题翻页答题链路：学习通手机版 `work/phone/doHomeWork` 一次只显示一题。
///
/// WebView 桥在 `chaoxing_answer_single_bridge.dart`，本文件只跑循环。
///
/// 整卷模式（`.questionLi` 全量提取）原样保留；本文件只负责单题模式的
/// WebView 桥与「提取 → 作答 → 填写 → 前进」循环。纯解析在
/// `chaoxing_answer_parse.dart`，JS 在 `chaoxing_answer_page_scripts.dart` /
/// `chaoxing_answer_scripts.dart`。
library;

import 'package:flutter/foundation.dart';
import 'package:qingdan/domain/answer_models.dart';

import 'answer_review.dart';
import 'chaoxing_answer_parse.dart';
import 'chaoxing_answer_pool.dart';
import 'chaoxing_answer_single_io.dart';
import 'chaoxing_answer_solver.dart';
import 'chaoxing_answer_stop.dart';
import 'chaoxing_answer_types.dart';

/// 单题模式下每次 JS 往返的上限。
///
/// 真机实测踩过：填写脚本要等页面自己的保存请求回来，页面不回来 JS 就永远
/// 不 resolve，整个循环连同「停止」一起钉死（界面停在「正在停止…」）。
/// 超时按「页面无响应」处理，让循环能继续 / 能停。
const Duration kSingleCallTimeout = Duration(seconds: 15);

/// 跑一轮单题模式。停止信号与整卷模式共用：随时中断，已填的保留。
///
/// [pool] 只约束「问模型」这一步：同页多题（复合题）最多 3 路同时在飞，
/// 填写仍严格按题序串行（保存是全局单把手，并发填会互相 abort）。
Future<AnswerRunResult> runSingleSession({
  required SingleQuestionBridge bridge,
  required AnswerSolver solver,
  required RunStopSignal stop,
  required DateTime Function() clock,
  void Function(int done, int total)? onProgress,
  SolvePool? pool,
  /// 暂停闸门：每题填完之后停在这里，不再翻到下一页。
  PauseGate? gate,
}) async {
  final SolvePool solvePool = pool ?? SolvePool();
  final DateTime startedAt = clock();
  final SinglePageData? first = parseSinglePage(await bridge.extractSingle());
  final int declaredTotal = first?.total ?? 0;
  if (first == null || first.questions.isEmpty) {
    return AnswerRunResult(
      questions: const <QuestionSnapshot>[],
      answers: const <QuestionAnswer>[],
      summary: AnswerSessionSummary(
        total: declaredTotal,
        succeeded: 0,
        pending: 0,
        failed: declaredTotal,
        inputTokens: 0,
        outputTokens: 0,
        startedAt: startedAt,
        finishedAt: clock(),
      ),
      fillErrors: const <String>['没识别到题目：确认当前停在学习通答题页'],
      singleMode: true,
    );
  }
  SinglePageData page = first;
  final int total = declaredTotal;
  onProgress?.call(0, total);

  final List<QuestionSnapshot> seen = <QuestionSnapshot>[];
  final List<QuestionAnswer> answers = <QuestionAnswer>[];
  final List<String> errors = <String>[];
  final Map<int, bool> pageOk = <int, bool>{};
  final Map<int, bool> pageLow = <int, bool>{};
  final Set<int> answered = <int>{};
  final Set<String> seenKeys = <String>{};
  // 简答题的 qid 随结果带出去：单题重答时页面已经翻走了，拿不到本页的
  // `SinglePageData`，只能靠结果自带的这一份判断「该不该合并进一个文本框」。
  final Set<String> essayQids = <String>{};
  int done = 0;
  int inputTokens = 0;
  int outputTokens = 0;
  bool stopped = false;
  final int limit = total > 0 ? total + 3 : 200;

  for (int step = 0; step < limit; step++) {
    if (stop.stopped) {
      stopped = true;
      break;
    }
    final int number = singlePageNumber(page, step + 1);
    debugPrint('[single] step=$step number=$number q=${page.questions.length} '
        'total=$total answered=${answered.length}');
    if (!answered.contains(number)) {
      bool ok = page.questions.isNotEmpty;
      bool low = false;
      if (page.questions.isEmpty) {
        errors.add('第 $number 题：没识别到题目');
        answers.add(QuestionAnswer.failure(number, '', '没识别到题目',
            source: AnswerSourceKind.none));
      }
      // 同页多题（复合题）先把模型请求全部发出去（受 [SolvePool] 限流），
      // 再按题序逐题取结果、逐题填写。填写不能并发：保存是全局单把手。
      final List<QuestionSnapshot> batch = <QuestionSnapshot>[];
      for (final QuestionSnapshot q in page.questions) {
        final String key = '$number|${q.qid}|${q.scope}';
        if (seenKeys.add(key)) seen.add(q);
        if (page.isEssay(q)) essayQids.add(q.qid);
        batch.add(q);
      }
      final List<Future<Answered?>> pending = <Future<Answered?>>[
        for (final QuestionSnapshot q in batch)
          solvePool.run<Answered?>(() async {
            try {
              return await stop.race(solver.solve(q));
            } catch (e) {
              // 单题抛错（题库异常等）不许中断整页：转成这一题的失败记录。
              // 停止信号已经置位时仍然按「停止」处理，不伪造失败。
              if (stop.stopped) return null;
              return Answered(
                answer: QuestionAnswer.failure(q.index, q.qid, '请求异常：$e'),
                inputTokens: 0,
                outputTokens: 0,
              );
            }
          }),
      ];
      for (int k = 0; k < batch.length; k++) {
        final QuestionSnapshot q = batch[k];
        debugPrint('[single] solve begin qid=${q.qid} type=${q.type}');
        final Answered? got = await pending[k];
        debugPrint('[single] solve end qid=${q.qid} got=${got != null}');
        if (got == null) {
          stopped = true;
          break;
        }
        inputTokens += got.inputTokens;
        outputTokens += got.outputTokens;
        final QuestionAnswer ans = got.answer;
        if (ans.isFailure) {
          ok = false;
          errors.add('第 $number 题：${ans.error}');
          answers.add(ans);
          continue;
        }
        debugPrint('[single] fill begin qid=${q.qid} letters=${ans.letters} '
            'blanks=${ans.blanks}');
        final String? err =
            await fillSingle(bridge, q, ans, essay: page.isEssay(q));
        debugPrint('[single] fill end qid=${q.qid} err=$err');
        if (err != null) {
          ok = false;
          errors.add('第 $number 题：$err');
          answers.add(ans.withError(err));
        } else {
          // 判据统一在 answer_review.dart：低置信度，或主观题不是题库命中。
          if (needsReview(q, ans)) low = true;
          answers.add(ans);
        }
      }
      if (stopped) {
        errors.add('第 $number 题：已停止，未答完');
        answers.add(QuestionAnswer.failure(number, '', '已停止，未答完',
            source: AnswerSourceKind.none));
        pageOk[number] = false;
        break;
      }
      pageOk[number] = ok;
      pageLow[number] = low;
      if (ok) {
        answered.add(number);
        done++;
        onProgress?.call(done, total > 0 ? total : done);
      }
      // 暂停只停在这一页填完、翻页之前：点「继续」从下一题接着走。
      if (gate != null) await stop.race(gate.wait());
      if (stop.stopped) {
        stopped = true;
        break;
      }
    }
    if (total > 0 && (answered.length >= total || number >= total)) break;
    debugPrint('[single] advance begin from=$number');
    final SinglePageData? next = await advanceSingle(
      bridge: bridge,
      stop: stop,
      page: page,
      answered: answered.toList(),
      total: total,
    );
    if (next == null) {
      if (total > 0 && answered.length < total) {
        errors.add('第 $number 题：无法前进（下一题与答题卡都没生效）');
      }
      break;
    }
    page = next;
  }
  if (stop.stopped) stopped = true;

  final int succeeded = pageOk.entries
      .where((MapEntry<int, bool> e) => e.value && !(pageLow[e.key] ?? false))
      .length;
  final int pending = pageOk.entries
      .where((MapEntry<int, bool> e) => e.value && (pageLow[e.key] ?? false))
      .length;
  final int totalCount = total > 0 ? total : pageOk.length;
  final int failed = totalCount - succeeded - pending;
  final List<int> missing = <int>[
    for (int n = 1; n <= totalCount; n++)
      if (!pageOk.containsKey(n)) n,
  ];
  if (missing.isNotEmpty) {
    // 逐题列表读的是 answers，不是 fillErrors；未处理的题也补一条失败记录，
    // 否则界面上的「逐题」看不到这些题号与原因。
    final String why = stopped ? '已停止，未作答' : '未作答';
    for (final int n in missing) {
      answers.add(QuestionAnswer.failure(n, '', why,
            source: AnswerSourceKind.none));
    }
    errors.add('${missingRangeLabel(missing)}：$why');
  }

  return AnswerRunResult(
    questions: seen,
    answers: answers,
    summary: AnswerSessionSummary(
      total: totalCount,
      succeeded: succeeded,
      pending: pending,
      failed: failed < 0 ? 0 : failed,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      startedAt: startedAt,
      finishedAt: clock(),
    ),
    fillErrors: errors,
    stopped: stopped,
    singleMode: true,
    essayQids: essayQids,
  );
}
