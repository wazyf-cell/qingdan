/// 预取链路的两个「一题都不填」出口：求解途中停止、预览里取消。
///
/// 从 `chaoxing_answer_prefetch_run.dart` 拆出来（那边加两条早退分支后
/// 到了 320 行，破了单文件 300 行上限）。两份结果的共同点是**页面未改动**，
/// 所以 `fillErrors` 只有一句话，成败全按「没填」算：
///  - 停止：算出来的标「已停止，未填写」，没算到的标「已停止，未作答」；
///  - 取消：算出来的保留答案，没算到的标「已取消，未填写」。
/// 真机 2026-12-05：停止后仍摆预览、确认了 0 题落库，故两条出口都在填之前。
library;

import 'package:qingdan/domain/answer_models.dart';

import 'chaoxing_answer_solver.dart';
import 'chaoxing_answer_types.dart';

/// 求解途中停止：页面还没动过，别再回第 1 题（`loadIndex(0)` 会真的翻页）。
AnswerRunResult prefetchStoppedResult({
  required List<QuestionSnapshot> all,
  required List<Answered> solved,
  required int total,
  required Set<String> essayQids,
  required DateTime startedAt,
  required DateTime finishedAt,
}) {
  return AnswerRunResult(
    questions: all,
    answers: <QuestionAnswer>[
      for (int i = 0; i < all.length; i++)
        if (i >= solved.length)
          QuestionAnswer.failure(i + 1, all[i].qid, '已停止，未作答',
              source: AnswerSourceKind.none)
        else if (solved[i].answer.isFailure)
          solved[i].answer
        else
          solved[i].answer.withError('已停止，未填写'),
    ],
    summary: _prefetchSummary(
      total: total,
      solved: solved,
      startedAt: startedAt,
      finishedAt: finishedAt,
    ),
    fillErrors: const <String>['已停止：页面未改动'],
    stopped: true,
    singleMode: true,
    essayQids: essayQids,
  );
}

/// 预览里取消：页面一题都没动。
AnswerRunResult prefetchCanceledResult({
  required List<QuestionSnapshot> all,
  required List<Answered> solved,
  required int total,
  required Set<String> essayQids,
  required DateTime startedAt,
  required DateTime finishedAt,
}) {
  return AnswerRunResult(
    questions: all,
    answers: <QuestionAnswer>[
      for (int i = 0; i < all.length; i++)
        solved.length > i
            ? solved[i].answer
            : QuestionAnswer.failure(i + 1, all[i].qid, '已取消，未填写',
                source: AnswerSourceKind.none),
    ],
    summary: _prefetchSummary(
      total: total,
      solved: solved,
      startedAt: startedAt,
      finishedAt: finishedAt,
    ),
    fillErrors: const <String>['已取消填写：页面未改动'],
    canceled: true,
    stopped: true,
    singleMode: true,
    essayQids: essayQids,
  );
}

/// 两种「没填」的汇总一致：成功 0、待确认 0、失败 = 全卷题数。
AnswerSessionSummary _prefetchSummary({
  required int total,
  required List<Answered> solved,
  required DateTime startedAt,
  required DateTime finishedAt,
}) {
  return AnswerSessionSummary(
    total: total,
    succeeded: 0,
    pending: 0,
    failed: total,
    inputTokens: solved.fold<int>(0, (int s, Answered a) => s + a.inputTokens),
    outputTokens: solved.fold<int>(0, (int s, Answered a) => s + a.outputTokens),
    startedAt: startedAt,
    finishedAt: finishedAt,
  );
}
