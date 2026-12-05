/// 逐题明细：每题标出具体来源（哪个库 / 哪份 AI），待确认只筛低置信，
/// 重答按「在完整结果里的位置」传参。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/answer_detail_sheet.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';
import 'package:qingdan/theme/app_theme.dart';

QuestionAnswer _answer(int index,
        {AnswerSourceKind source = AnswerSourceKind.ai,
        String label = '',
        double confidence = 0.95}) =>
    QuestionAnswer(
      index: index,
      qid: 'q$index',
      letters: const <String>['A'],
      blanks: const <String>[],
      confidence: confidence,
      source: source,
      sourceLabel: label,
    );

AnswerRunResult _result(List<QuestionAnswer> answers) => AnswerRunResult(
      questions: const <QuestionSnapshot>[],
      answers: answers,
      summary: AnswerSessionSummary(
        total: answers.length,
        succeeded: answers.where((QuestionAnswer a) => !a.isLowConfidence).length,
        pending: answers.where((QuestionAnswer a) => a.isLowConfidence).length,
        failed: 0,
        inputTokens: 0,
        outputTokens: 0,
        startedAt: DateTime(2026, 12, 2, 9, 0),
        finishedAt: DateTime(2026, 12, 2, 9, 1),
      ),
      fillErrors: const <String>[],
    );

Future<void> _open(WidgetTester tester, AnswerRunResult result,
    {bool pendingOnly = false,
    ValueChanged<int>? onReveal,
    Future<void> Function(int position)? onReanswer}) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: Builder(
        builder: (BuildContext context) => TextButton(
          onPressed: () => showAnswerDetailSheet(
            context,
            result: result,
            onReveal: onReveal ?? (int _) {},
            pendingOnly: pendingOnly,
            onReanswer: onReanswer,
          ),
          child: const Text('打开'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('每题标出来源：题库带库名、AI 带配置名、没记就只写大类',
      (WidgetTester tester) async {
    await _open(
      tester,
      _result(<QuestionAnswer>[
        _answer(1, source: AnswerSourceKind.bank, label: '甲库'),
        _answer(2, label: 'DeepSeek'),
        _answer(3),
      ]),
    );
    expect(find.text('第 1 题 · 题库 · 甲库'), findsOneWidget);
    expect(find.text('第 2 题 · AI · DeepSeek'), findsOneWidget);
    expect(find.text('第 3 题 · AI'), findsOneWidget);
  });

  testWidgets('待确认筛选：只列低置信的题，标题带数量',
      (WidgetTester tester) async {
    await _open(
      tester,
      _result(<QuestionAnswer>[
        _answer(1),
        _answer(2, confidence: 0.3),
        _answer(3, confidence: 0.2),
      ]),
      pendingOnly: true,
    );
    expect(find.byKey(const ValueKey<String>('answer-pending-title')),
        findsOneWidget);
    expect(find.textContaining('待确认 2 题'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('answer-item-1')), findsNothing);
    expect(find.byKey(const ValueKey<String>('answer-item-2')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('answer-item-3')), findsOneWidget);
  });

  testWidgets('重答传完整结果里的位置：筛过的列表也不串题',
      (WidgetTester tester) async {
    final List<int> reanswered = <int>[];
    await _open(
      tester,
      _result(<QuestionAnswer>[
        _answer(1),
        _answer(2, confidence: 0.3),
        _answer(3, confidence: 0.2),
      ]),
      pendingOnly: true,
      onReanswer: (int pos) async => reanswered.add(pos),
    );
    await tester.tap(find.byKey(const ValueKey<String>('answer-reanswer-3')));
    await tester.pumpAndSettle();
    expect(reanswered, <int>[2], reason: '第 3 题在完整结果里的位置是 2');
  });

  testWidgets('点一行跳到该题：传出去的是题号', (WidgetTester tester) async {
    final List<int> revealed = <int>[];
    await _open(tester, _result(<QuestionAnswer>[_answer(7)]),
        onReveal: revealed.add);
    await tester.tap(find.byKey(const ValueKey<String>('answer-item-7')));
    await tester.pumpAndSettle();
    expect(revealed, <int>[7]);
  });

  testWidgets('判断题副标题显示「对」，不露 true', (WidgetTester tester) async {
    final AnswerRunResult r = AnswerRunResult(
      questions: const <QuestionSnapshot>[
        QuestionSnapshot(
          index: 3,
          qid: 'q3',
          type: AnswerQuestionType.judge,
          stem: '判断题题干',
          options: <AnswerOption>[
            AnswerOption(letter: 'true', text: '对'),
            AnswerOption(letter: 'false', text: '错'),
          ],
        ),
      ],
      answers: const <QuestionAnswer>[
        QuestionAnswer(
          index: 3,
          qid: 'q3',
          letters: <String>['true'],
          blanks: <String>[],
          confidence: 0.95,
        ),
      ],
      summary: AnswerSessionSummary(
        total: 1,
        succeeded: 1,
        pending: 0,
        failed: 0,
        inputTokens: 0,
        outputTokens: 0,
        startedAt: DateTime(2026, 12, 2, 9, 0),
        finishedAt: DateTime(2026, 12, 2, 9, 1),
      ),
      fillErrors: const <String>[],
    );
    await _open(tester, r);
    expect(find.textContaining('对（95%'), findsOneWidget);
    expect(find.textContaining('true'), findsNothing);
  });

  testWidgets('题库答错时的解析字段也显示在副标题里', (WidgetTester tester) async {
    await _open(
      tester,
      _result(<QuestionAnswer>[
        QuestionAnswer(
          index: 4,
          qid: 'q4',
          letters: const <String>['A', 'C'],
          blanks: const <String>[],
          confidence: 1,
          explanation: '来自题库',
          source: AnswerSourceKind.bank,
          sourceLabel: '乙库',
        ),
      ]),
    );
    expect(find.text('第 4 题 · 题库 · 乙库'), findsOneWidget);
    expect(find.textContaining('AC'), findsOneWidget);
    expect(find.textContaining('来自题库'), findsOneWidget);
  });
}
