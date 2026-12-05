/// 顶栏进度文案：求解说「求解 n/m」，回填说「回填 n/m」。
///
/// 两段的计数各自从 0 起，混用同一个动词会看成「倒退」：2026-12-02 真机上
/// 求解跑到 49/49、确认预览后回填又从 0 起，顶栏却一直写「求解」。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/features/chaoxing/chaoxing_answer_appbar.dart';
import 'package:qingdan/theme/app_theme.dart';

Widget _bar(
        {required bool filling,
        int done = 3,
        int total = 49,
        bool previewing = false}) =>
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        appBar: AnswerAppBar(
          title: '答题 · 测试',
          running: true,
          canStart: true,
          done: done,
          total: total,
          result: null,
          filling: filling,
          previewing: previewing,
          sourceLabel: null,
          onStart: () {},
          onStop: () {},
          onClearAndRestart: () {},
        ),
      ),
    );

void main() {
  testWidgets('求解阶段：写「求解 n/m」', (WidgetTester tester) async {
    await tester.pumpWidget(_bar(filling: false));
    expect(find.text('求解 3/49'), findsOneWidget);
    expect(find.text('回填 3/49'), findsNothing);
  });

  testWidgets('回填阶段：写「回填 n/m」', (WidgetTester tester) async {
    await tester.pumpWidget(_bar(filling: true));
    expect(find.text('回填 3/49'), findsOneWidget);
    expect(find.text('求解 3/49'), findsNothing);
  });

  testWidgets('还没读到总数时不说数字，避免「求解…」被当成 0', (WidgetTester tester) async {
    await tester.pumpWidget(_bar(filling: false, done: 0, total: 0));
    expect(find.text('求解…'), findsOneWidget);
  });

  testWidgets('预览开着：写「待确认 n 题」，暂停/停止收起', (WidgetTester tester) async {
    // 2026-12-05 真机：预览遮罩盖住顶栏，点「停止」只会落在遮罩上，
    // 按钮看着能点实则不通——预览期间索性不摆这两颗。
    await tester.pumpWidget(_bar(filling: false, previewing: true));
    expect(find.text('待确认 49 题'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('answer-stop')), findsNothing);
    expect(find.byKey(const ValueKey<String>('answer-pause')), findsNothing);
  });
}
