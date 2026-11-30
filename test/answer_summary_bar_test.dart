/// 汇总条：来源统计要跟答案本身对得上。
///
/// 2026-11-30 真机验收踩过：题库请求体丢了，7 题全标 AI，界面上只有「成功 6」
/// 看不出题库根本没参与。汇总条加「题库 N · AI M」，这里钉住计数口径。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/answer_summary_bar.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';
import 'package:qingdan/theme/app_theme.dart';

QuestionAnswer _answer(int index, AnswerSourceKind source) => QuestionAnswer(
      index: index,
      qid: 'q$index',
      letters: const <String>['A'],
      blanks: const <String>[],
      confidence: 0.95,
      source: source,
    );

void main() {
  testWidgets('汇总条列出题库 / AI 各自命中的题数', (WidgetTester tester) async {
    final AnswerRunResult result = AnswerRunResult(
      questions: const <QuestionSnapshot>[],
      answers: <QuestionAnswer>[
        _answer(1, AnswerSourceKind.bank),
        _answer(2, AnswerSourceKind.bank),
        _answer(3, AnswerSourceKind.ai),
      ],
      summary: AnswerSessionSummary(
        total: 3,
        succeeded: 3,
        pending: 0,
        failed: 0,
        inputTokens: 100,
        outputTokens: 20,
        startedAt: DateTime(2026, 11, 30, 12, 0),
        finishedAt: DateTime(2026, 11, 30, 12, 1, 23),
      ),
      fillErrors: const <String>[],
    );

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: AnswerSummaryBar(result: result, onReveal: (QuestionSnapshot _) {}),
      ),
    ));

    expect(
      find.textContaining('成功 3 · 待确认 0 · 失败 0 · 题库 2 · AI 1'),
      findsOneWidget,
    );
    expect(find.textContaining('用时 1:23'), findsOneWidget);
    expect(find.textContaining('120 tokens'), findsOneWidget);
  });

  testWidgets('题库一条没命中时也照实写「题库 0」', (WidgetTester tester) async {
    final AnswerRunResult result = AnswerRunResult(
      questions: const <QuestionSnapshot>[],
      answers: <QuestionAnswer>[_answer(1, AnswerSourceKind.ai)],
      summary: AnswerSessionSummary(
        total: 1,
        succeeded: 1,
        pending: 0,
        failed: 0,
        inputTokens: 0,
        outputTokens: 0,
        startedAt: DateTime(2026, 11, 30, 12, 0),
        finishedAt: DateTime(2026, 11, 30, 12, 0, 10),
      ),
      fillErrors: const <String>[],
    );

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: AnswerSummaryBar(result: result, onReveal: (QuestionSnapshot _) {}),
      ),
    ));

    expect(find.textContaining('题库 0 · AI 1'), findsOneWidget);
  });
}
