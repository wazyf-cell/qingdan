/// 整卷页（一页 DOM 里渲染了全部题）的作答链路。
///
/// 从 `chaoxing_answer_controller.dart` 拆出来：控制器只留「选哪条链路」，
/// 这条链路自己的编排（提取 → 并发求解 → 整卷预览 → 串行填写 → 汇总）
/// 放这里，两边都守得住 300 行。
///
/// 填写一律串行：学习通的保存是全局单把手，并发填会互相 abort（MultiAI 实测坑）。
/// 有 [beforeFill] 时**先确认后填**：预览之前页面一题都不动，取消是干净的。
library;

import 'dart:async';

import 'package:qingdan/domain/answer_models.dart';

import 'answer_review.dart';
import 'chaoxing_answer_parse.dart';
import 'chaoxing_answer_pool.dart';
import 'chaoxing_answer_preview.dart';
import 'chaoxing_answer_solver.dart';
import 'chaoxing_answer_stop.dart';
import 'chaoxing_answer_types.dart';

/// 跑一轮整卷作答。
Future<AnswerRunResult> runPaperSession({
  required AnswerPageBridge bridge,
  required AnswerSolver solver,
  required RunStopSignal stop,
  required DateTime Function() clock,
  required SolvePool pool,
  void Function(int done, int total)? onProgress,
  /// 写页面之前把整卷摆给用户确认；返回 false = 取消，一题都不填。
  Future<bool> Function(PaperPreview preview)? beforeFill,
  /// 暂停闸门：每题填完之后停在这里，不再开始下一题。
  PauseGate? gate,
}) async {
  final DateTime startedAt = clock();
  final ({List<QuestionSnapshot> questions, Set<String> essayQids}) extracted =
      parseExtracted(await bridge.extract());
  final List<QuestionSnapshot> questions = extracted.questions;
  final Set<String> essayQids = extracted.essayQids;
  final int total = questions.length;
  // 提取完先报一次 0/n：卡在模型上时界面也该显示「正在作答 0/7」，
  // 而不是一直停在识别阶段的 0/0（真机上看着像没反应）。
  onProgress?.call(0, total);

  final List<QuestionAnswer?> answers =
      List<QuestionAnswer?>.filled(total, null, growable: true);
  final List<(int, int)> tokens =
      List<(int, int)>.filled(total, (0, 0), growable: true);
  final List<String> fillErrors = <String>[];
  final List<bool> filled = List<bool>.filled(total, false, growable: true);
  // 每题算完就通知「可以填了」；填写按题序消费。
  final List<Completer<void>> ready = <Completer<void>>[
    for (int i = 0; i < total; i++) Completer<void>(),
  ];

  int done = 0;
  int next = 0;

  /// 填一题。按列表位置取题，不拿答案里的 index 反查——提取序号可能不连续，
  /// 用 `questions[a.index - 1]` 会错位甚至越界。
  Future<void> fillAt(int i) async {
    final QuestionAnswer? a = answers[i];
    if (a == null || a.isFailure) return;
    final QuestionSnapshot q = questions[i];
    // `essay` 与结果里的 `essayQids` 同源（都出自 `parseExtracted` 的
    // `isEssayType`）：简答要把整段写进第一个编辑器，不能按 `.editorBlank`
    // 逐空铺开。首轮没有 result，直接用解析阶段算好的这份集合判。
    final Map<String, Object?> payload = <String, Object?>{
      'qid': q.qid,
      'scope': q.scope,
      'type': AnswerSolver.jsType(q.type),
      'letters': a.letters,
      'blanks': a.blanks,
      'essay': essayQids.contains(q.qid),
    };
    String? error;
    try {
      final Map<String, Object?>? res =
          AnswerSolver.decode(await bridge.fillOne(payload));
      if (res == null || res['ok'] != true) {
        error = '第 ${q.index} 题填写失败：${res?['detail'] ?? '页面无响应'}';
      }
    } on Exception catch (e) {
      error = '第 ${q.index} 题填写异常：$e';
    }
    if (error != null) {
      fillErrors.add(error);
      answers[i] = a.withError(error);
    } else {
      filled[i] = true;
    }
  }

  // 填写一律串行（保存是全局单把手），但**不攒到最后**：某题算完就填，
  // 这样一道卡死的模型请求不会把前面已经算好的六题一起拖住。
  Future<void> drain() async {
    for (int i = 0; i < total; i++) {
      final bool? ok = await stop.race(ready[i].future.then((_) => true));
      if (ok != true || stop.stopped) return;
      await fillAt(i);
      // 暂停只停在这里：这一题已经填完，下一题先不开始。
      if (gate != null) await stop.race(gate.wait());
      if (stop.stopped) return;
    }
  }

  Future<void> worker() async {
    while (!stop.stopped) {
      final int i = next++;
      if (i >= total) return;
      // race：停止信号一到就不再等这题（模型可能还挂在 60 秒超时上）。
      final Answered? a = await stop.race(solver.solve(questions[i]));
      if (a == null) return;
      answers[i] = a.answer;
      tokens[i] = (a.inputTokens, a.outputTokens);
      done++;
      onProgress?.call(done, total);
      if (!ready[i].isCompleted) ready[i].complete();
    }
  }

  final List<Future<void>> solving = <Future<void>>[
    for (int w = 0; w < pool.capacity; w++) worker(),
  ];
  if (beforeFill == null || total == 0) {
    await Future.wait(<Future<void>>[drain(), ...solving]);
  } else {
    // 整卷页：先算完、把整卷摆给用户确认，再动页面。
    await Future.wait(solving);
    // 求解途中点了「停止」：不摆预览。预览只能「确认填写」，而停止信号会让
    // 下面的填写循环在第一题就退出——真机 2026-12-05 验收：确认后 0/7 全失败，
    // 白问一次。停止就按停止收口（算出的题在下面统一标「已停止，未填写」）。
    final bool go = stop.stopped
        ? false
        : await beforeFill(PaperPreview.fromAnswers(questions, answers));
    // stop.stopped 时 go=false 但不走「取消」返回：交给后面的填写循环
    // （第一题就 break）与统一收口，结果标 stopped 而不是 canceled。
    if (!go && !stop.stopped) {
      return AnswerRunResult(
        questions: questions,
        answers: <QuestionAnswer>[
          for (int i = 0; i < total; i++)
            answers[i] ??
                QuestionAnswer.failure(questions[i].index, questions[i].qid,
                    '已取消，未填写',
                    source: AnswerSourceKind.none),
        ],
        summary: _summary(questions, tokens, startedAt, clock,
            succeeded: 0, pending: 0, failed: total),
        fillErrors: const <String>['已取消填写：页面未改动'],
        canceled: true,
        stopped: true,
        essayQids: essayQids,
      );
    }
    for (int i = 0; i < total; i++) {
      if (stop.stopped) break;
      await fillAt(i);
      // 最后一题填完就收尾：再等暂停闸门会让整轮不返回（题都填完了，
      // 界面却停在「已暂停」，结果也不出）。
      if (i == total - 1) break;
      if (gate != null) await stop.race(gate.wait());
    }
  }

  // 停止时已经算出答案、但还没轮到的题不能算「成功」——逐题标明未填写，
  // 否则汇总会把没落进页面的答案算成已答，用户核对时对不上。
  for (int i = 0; i < total; i++) {
    if (filled[i]) continue;
    final QuestionAnswer? a = answers[i];
    if (a != null && !a.isFailure) {
      answers[i] = a.withError('已停止，未填写');
    }
  }

  // 三类计数互斥且严格覆盖全部题：失败（识别或填写）> 待确认 > 成功。
  final List<QuestionAnswer> finalAnswers = <QuestionAnswer>[];
  int succeeded = 0;
  int pending = 0;
  int failed = 0;
  for (int i = 0; i < total; i++) {
    final QuestionAnswer a = answers[i] ??
        QuestionAnswer.failure(i + 1, questions[i].qid,
            stop.stopped ? '已停止，未作答' : '未处理',
            source: AnswerSourceKind.none);
    finalAnswers.add(a);
    if (a.isFailure) {
      failed++;
    } else if (needsReview(questions[i], a)) {
      pending++;
    } else {
      succeeded++;
    }
  }

  return AnswerRunResult(
    questions: questions,
    answers: finalAnswers,
    summary: _summary(questions, tokens, startedAt, clock,
        succeeded: succeeded, pending: pending, failed: failed),
    fillErrors: fillErrors,
    stopped: stop.stopped,
    essayQids: essayQids,
  );
}

AnswerSessionSummary _summary(
  List<QuestionSnapshot> questions,
  List<(int, int)> tokens,
  DateTime startedAt,
  DateTime Function() clock, {
  required int succeeded,
  required int pending,
  required int failed,
}) {
  int inTok = 0;
  int outTok = 0;
  for (final (int, int) t in tokens) {
    inTok += t.$1;
    outTok += t.$2;
  }
  return AnswerSessionSummary(
    total: questions.length,
    succeeded: succeeded,
    pending: pending,
    failed: failed,
    inputTokens: inTok,
    outputTokens: outTok,
    startedAt: startedAt,
    finishedAt: clock(),
  );
}
