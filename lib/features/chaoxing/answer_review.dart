/// 「待确认」的唯一判据。
///
/// 为什么要有这个文件：预览、汇总条、逐题明细、三条回填链的计数各算各的，
/// 判据都是 `a.isLowConfidence`。这漏掉了一整类题——**主观题由 AI 生成**。
/// 学习通的填空/简答/名词解释/论述全部映射到 `AnswerQuestionType.blank`，
/// AI 给的简答答案置信度常常不低，于是被算成「成功」，用户在明细里看不到
/// 「这句是模型写的、值得再看一眼」。
///
/// 判据只有一条，改动只改这里：
/// - 失败 → 不算待确认（失败是另一档，单独计数）；
/// - 低置信度 → 待确认（原逻辑）；
/// - 主观题且不是题库命中 → 待确认（AI 写的，哪怕置信度高）。
///
/// 题库命中的主观题不算待确认：那是原题原答案，逐字可信。
library;

import 'package:qingdan/domain/answer_models.dart';

/// 这一题是否需要用户再看一眼（有题目快照时用这个）。
bool needsReview(QuestionSnapshot? q, QuestionAnswer a) =>
    needsReviewOf(q?.subjective ?? false, a);

/// 只有「是不是主观题」时用的核心判据；[needsReview] 转调它。
bool needsReviewOf(bool subjective, QuestionAnswer a) {
  if (a.isFailure) return false;
  if (a.isLowConfidence) return true;
  return subjective && a.source != AnswerSourceKind.bank;
}

/// 待确认的原因，给明细行拼在答案后面；不需要确认时返回 null。
///
/// 单独抽出来是因为三处展示（预览、明细、汇总）要用同一句话，
/// 各写一份必然漂移。
String? reviewReason(QuestionSnapshot? q, QuestionAnswer a) =>
    reviewReasonOf(q?.subjective ?? false, a);

/// [reviewReason] 的无快照版本。
String? reviewReasonOf(bool subjective, QuestionAnswer a) {
  if (!needsReviewOf(subjective, a)) return null;
  if (subjective && a.source == AnswerSourceKind.ai) return 'AI · 主观';
  return '低置信度';
}

/// 进度行里的来源短名：题库命中写库名，AI 写「AI」，未命中写「—」。
///
/// 顶栏那句「求解 12/49 · 夹具库」用的就是它。名字优先用 `sourceLabel`
/// （`answer_bank_match.dart` 命中时写进去的库名），没名字才退回大类。
String answerSourceText(QuestionAnswer a) {
  final String label = a.sourceLabel.trim();
  if (label.isNotEmpty) return label;
  return switch (a.source) {
    AnswerSourceKind.bank => '题库',
    AnswerSourceKind.ai => 'AI',
    AnswerSourceKind.none => '—',
  };
}
