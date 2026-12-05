/// 三段进度：阶段推导、当前段高亮、求解段带 done/total、没跑时不占位。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/features/chaoxing/answer_stage_progress.dart';
import 'package:qingdan/theme/app_theme.dart';

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(theme: AppTheme.light(), home: Scaffold(body: child)));

void main() {
  test('阶段推导：没跑 → null；没总数 → 识别；解到一半 → 求解；解完 → 回填', () {
    expect(answerStageOf(running: false, done: 0, total: 0), isNull);
    expect(answerStageOf(running: false, done: 3, total: 3), isNull);
    expect(answerStageOf(running: true, done: 0, total: 0),
        AnswerStage.recognize);
    expect(answerStageOf(running: true, done: 2, total: 5), AnswerStage.solve);
    expect(answerStageOf(running: true, done: 5, total: 5), AnswerStage.fill);
  });

  testWidgets('识别阶段：三段都在、进度条不确定、说明在', (WidgetTester tester) async {
    await _pump(
        tester,
        const AnswerStageProgress(
            running: true, done: 0, total: 0, note: '正在识别题目…'));
    expect(find.text('识别'), findsOneWidget);
    expect(find.text('求解'), findsOneWidget);
    expect(find.text('回填'), findsOneWidget);
    expect(find.text('正在识别题目…'), findsOneWidget);
    final LinearProgressIndicator bar = tester.widget(
        find.byKey(const ValueKey<String>('answer-progress')));
    expect(bar.value, isNull, reason: '还不知道几题，用不确定态');
  });

  testWidgets('求解阶段：显示 done/total，进度条按比例', (WidgetTester tester) async {
    await _pump(
        tester,
        const AnswerStageProgress(
            running: true, done: 2, total: 5, note: '正在作答 2/5…'));
    expect(find.text('求解 2/5'), findsOneWidget);
    final LinearProgressIndicator bar = tester.widget(
        find.byKey(const ValueKey<String>('answer-progress')));
    expect(bar.value, closeTo(0.4, 0.001));
  });

  testWidgets('回填阶段：三段不再显示求解计数，进度条满格', (WidgetTester tester) async {
    await _pump(
        tester,
        const AnswerStageProgress(
            running: true, done: 5, total: 5, note: '正在填写 5/5…'));
    expect(find.text('求解'), findsOneWidget);
    expect(find.text('求解 5/5'), findsNothing);
    final LinearProgressIndicator bar = tester.widget(
        find.byKey(const ValueKey<String>('answer-progress')));
    expect(bar.value, 1.0);
  });

  testWidgets('没在跑也没有说明：整块不占位', (WidgetTester tester) async {
    await _pump(
        tester,
        const AnswerStageProgress(running: false, done: 0, total: 0));
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('识别'), findsNothing);
    expect(find.byKey(const ValueKey<String>('answer-note')), findsNothing);
  });

  testWidgets('跑完只留一句说明：不画进度条，三段退回未开始态',
      (WidgetTester tester) async {
    await _pump(tester,
        const AnswerStageProgress(running: false, done: 5, total: 5, note: '已完成'));
    expect(find.text('已完成'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  test('阶段推导：填过答案时即使没在跑，也停在回填', () {
    // 2026-12-02 HONOR 真机：整卷填完后页头还是「○ 识别 ○ 求解 ○ 回填」，
    // 看起来像没执行过。跑完且落过答案时三段应当全部呈「已过」。
    expect(answerStageOf(running: false, done: 5, total: 5, filled: true),
        AnswerStage.fill);
    // 没填过（取消 / 全失败）仍退回 null，不能画成全过。
    expect(answerStageOf(running: false, done: 5, total: 5, filled: false),
        isNull);
  });

  testWidgets('填完后三段都画成已过，且不画进度条', (WidgetTester tester) async {
    await _pump(
        tester,
        const AnswerStageProgress(
            running: false, done: 5, total: 5, filled: true, note: '已填完'));
    expect(find.text('已填完'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    // 三段全部是实心勾，不再是空心圈。
    expect(find.byIcon(Icons.check_circle), findsNWidgets(3));
    expect(find.byIcon(Icons.circle_outlined), findsNothing);
  });

  // 2026-12-02 真机：回填的计数从 0 起，靠 done<total 推阶段会把回填画成求解，
  // 顶栏那句也跟着写「求解 0/49」——明明已经在写页面了。
  test('确认预览之后：计数从 0 起也判为回填', () {
    expect(
        answerStageOf(running: true, done: 0, total: 49, filling: true),
        AnswerStage.fill);
    expect(
        answerStageOf(running: true, done: 3, total: 49, filling: true),
        AnswerStage.fill);
  });

  testWidgets('回填阶段：求解段已过、回填段当当前段、进度条按回填数走',
      (WidgetTester tester) async {
    await _pump(
        tester,
        const AnswerStageProgress(
            running: true,
            done: 0,
            total: 49,
            filling: true,
            note: '正在回填 0/49…'));
    expect(find.text('求解'), findsOneWidget, reason: '回填时不再显示求解计数');
    expect(find.text('求解 0/49'), findsNothing);
    expect(find.text('正在回填 0/49…'), findsOneWidget);
    final LinearProgressIndicator bar = tester.widget(
        find.byKey(const ValueKey<String>('answer-progress')));
    expect(bar.value, 0.0);
  });
}
