/// 一次答题会话的汇总（顶部横条用）。
///
/// 从 `answer_models.dart` 拆出来：那边加上题目来源名后顶到 306 行。
/// 旧 import 照常可用（answer_models.dart 里有 export）。
library;

class AnswerSessionSummary {
  const AnswerSessionSummary({
    required this.total,
    required this.succeeded,
    required this.pending,
    required this.failed,
    required this.inputTokens,
    required this.outputTokens,
    required this.startedAt,
    this.finishedAt,
  });

  final int total;
  final int succeeded;
  final int pending;
  final int failed;
  final int inputTokens;
  final int outputTokens;
  final DateTime startedAt;
  final DateTime? finishedAt;

  int get totalTokens => inputTokens + outputTokens;

  Duration get elapsed => (finishedAt ?? startedAt).difference(startedAt);
}
