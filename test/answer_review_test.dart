/// 「待确认」的单一判据，以及每个调用点是否真的跟着它走。
///
/// 为什么值得单独钉：这个判据原来是 `a.isLowConfidence`，散在预览、汇总条、
/// 逐题明细、三条回填链里各写一遍。漏掉的是「主观题由 AI 写」这一整类——
/// 学习通把简答/论述映射到 `AnswerQuestionType.blank`，AI 给的简答置信度
/// 常常不低，于是被算成成功，用户在明细里看不到「这句是模型写的」。
///
/// 所以这里分两层：先钉判据本身（真值表），再钉每个消费方确实调用了它
/// （用一条主观题 + 高置信度 AI 答案去跑，凡是还留着旧判据的地方都会红）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/answer_review.dart';
import 'package:qingdan/features/chaoxing/answer_summary_bar.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_preview.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_solver.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';
import 'package:qingdan/theme/app_theme.dart';

QuestionSnapshot _q(int index, {bool subjective = false}) => QuestionSnapshot(
      index: index,
      qid: 'q$index',
      type: AnswerQuestionType.blank,
      stem: '第 $index 题',
      options: const <AnswerOption>[],
      subjective: subjective,
    );

QuestionAnswer _a(
  int index, {
  AnswerSourceKind source = AnswerSourceKind.ai,
  double confidence = 0.92,
}) =>
    QuestionAnswer(
      index: index,
      qid: 'q$index',
      letters: const <String>[],
      blanks: const <String>['论述内容'],
      confidence: confidence,
      source: source,
    );

QuestionAnswer _failed(int index) =>
    QuestionAnswer.failure(index, 'q$index', '题库超时');

void main() {
  group('判据真值表', () {
    test('客观题高置信度：不算待确认', () {
      expect(needsReviewOf(false, _a(1)), isFalse);
      expect(reviewReasonOf(false, _a(1)), isNull);
    });

    test('低置信度：算待确认，原因是低置信度', () {
      final QuestionAnswer a = _a(1, confidence: 0.3);
      expect(needsReviewOf(false, a), isTrue);
      expect(needsReviewOf(true, a), isTrue);
      expect(reviewReasonOf(false, a), '低置信度');
    });

    test('主观题由 AI 写、置信度不低：算待确认，原因是 AI · 主观', () {
      final QuestionAnswer a = _a(1);
      expect(needsReviewOf(true, a), isTrue);
      expect(reviewReasonOf(true, a), 'AI · 主观');
    });

    test('主观题命中题库：不算待确认（原题原答案，逐字可信）', () {
      final QuestionAnswer a = _a(1, source: AnswerSourceKind.bank);
      expect(needsReviewOf(true, a), isFalse);
      expect(reviewReasonOf(true, a), isNull);
    });

    test('失败不进待确认：失败是另一档，单独计数', () {
      final QuestionAnswer a = _failed(1);
      expect(needsReviewOf(true, a), isFalse);
      expect(needsReviewOf(false, a), isFalse);
      expect(reviewReasonOf(true, a), isNull);
    });

    test('没有题目快照时按客观题处理，不崩', () {
      expect(needsReview(null, _a(1)), isFalse);
      expect(needsReview(null, _a(1, confidence: 0.2)), isTrue);
      expect(reviewReason(null, _a(1)), isNull);
    });
  });

  group('预览跟判据走', () {
    test('主观题 AI 答案进待确认，并在答案后面标来源', () {
      final PaperPreview p = PaperPreview.of(
        <SinglePageData>[
          SinglePageData(
            current: 1,
            total: 2,
            questions: <QuestionSnapshot>[_q(1, subjective: true), _q(2)],
          ),
        ],
        <Answered>[
          Answered(answer: _a(1), inputTokens: 1, outputTokens: 1),
          Answered(answer: _a(2), inputTokens: 1, outputTokens: 1),
        ],
        total: 2,
      );
      expect(p.rows[0].subjective, isTrue);
      expect(p.rows[0].isLow, isTrue);
      expect(p.rows[0].answerText, contains('AI · 主观'));
      expect(p.rows[1].isLow, isFalse);
      expect(p.rows[1].answerText, isNot(contains('AI · 主观')));
      expect(p.lowCount, 1);
    });

    test('fromAnswers 这条装配也带主观标记', () {
      final PaperPreview p = PaperPreview.fromAnswers(
        <QuestionSnapshot>[_q(1, subjective: true)],
        <QuestionAnswer>[_a(1)],
      );
      expect(p.rows.single.subjective, isTrue);
      expect(p.rows.single.isLow, isTrue);
    });
  });

  group('单题重答的计数跟判据走', () {
    AnswerRunResult build() => AnswerRunResult(
          questions: <QuestionSnapshot>[_q(1, subjective: true), _q(2)],
          answers: <QuestionAnswer>[
            _a(1, source: AnswerSourceKind.bank),
            _a(2),
          ],
          summary: AnswerSessionSummary(
            total: 2,
            succeeded: 2,
            pending: 0,
            failed: 0,
            inputTokens: 0,
            outputTokens: 0,
            startedAt: DateTime(2026, 12, 2, 9, 0),
            finishedAt: DateTime(2026, 12, 2, 9, 1),
          ),
          fillErrors: const <String>[],
        );

    test('主观题从题库答案换成 AI 答案：成功减一、待确认加一', () {
      final AnswerRunResult before = build();
      // 主观题命中题库算成功，这是基线。
      expect(needsReview(before.snapshotAt(0), before.answers[0]), isFalse);

      final AnswerRunResult after = before.replaceAnswerAt(0, _a(1));
      expect(after.summary.succeeded, 1);
      expect(after.summary.pending, 1);
      expect(after.summary.failed, 0);
    });

    test('客观题重答不影响待确认计数', () {
      final AnswerRunResult after = build().replaceAnswerAt(1, _a(2));
      expect(after.summary.succeeded, 2);
      expect(after.summary.pending, 0);
    });
  });

  testWidgets('汇总条点出「主观 N 题由 AI 写」', (WidgetTester tester) async {
    final AnswerRunResult result = AnswerRunResult(
      questions: <QuestionSnapshot>[_q(1, subjective: true), _q(2)],
      answers: <QuestionAnswer>[_a(1), _a(2)],
      summary: AnswerSessionSummary(
        total: 2,
        succeeded: 1,
        pending: 1,
        failed: 0,
        inputTokens: 10,
        outputTokens: 5,
        startedAt: DateTime(2026, 12, 2, 9, 0),
        finishedAt: DateTime(2026, 12, 2, 9, 1),
      ),
      fillErrors: const <String>[],
    );

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: AnswerSummaryBar(result: result, onReveal: (int _) {}),
      ),
    ));

    final String metrics = tester
        .widget<Text>(
            find.byKey(const ValueKey<String>('answer-summary-metrics')))
        .data!;
    expect(metrics, contains('AI 2（主观 1）'));
  });
}
