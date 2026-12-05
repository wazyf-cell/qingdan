/// 整卷预览面板本身：标题计数、面板外点击、三个出口、预览期间停止。
///
/// 从 `chaoxing_answer_preview_test.dart` 拆出来（那边加上预览期间停止的
/// 用例后到了 377 行）。这里直接走 `confirmPaperPreview`，不自己再包一层
/// `showModalBottomSheet`：动画开关、遮罩行为都在那个函数里，绕开它测不到。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_preview.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_solver.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';
import 'package:qingdan/theme/app_theme.dart';

QuestionSnapshot _q(int index) => QuestionSnapshot(
      index: index,
      qid: 'q$index',
      type: AnswerQuestionType.single,
      stem: '第 $index 题',
      options: const <AnswerOption>[],
    );

Answered _a(int index, {double confidence = 0.9}) => Answered(
      answer: QuestionAnswer(
        index: index,
        qid: 'q$index',
        letters: const <String>['A'],
        blanks: const <String>[],
        confidence: confidence,
      ),
      inputTokens: 10,
      outputTokens: 5,
    );

Widget host(PaperPreview p,
        {ValueChanged<bool?>? onPop, RunStopSignal? stop}) =>
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext ctx) => TextButton(
            key: const ValueKey<String>('open'),
            onPressed: () async {
              final bool ok = await confirmPaperPreview(ctx, p, stop: stop);
              onPop?.call(ok);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

PaperPreview sample() => PaperPreview.of(
      <SinglePageData>[
        SinglePageData(
            current: 1, total: 3, questions: <QuestionSnapshot>[_q(1)]),
        SinglePageData(
            current: 2, total: 3, questions: <QuestionSnapshot>[_q(2)]),
      ],
      <Answered>[_a(1), _a(2, confidence: 0.3)],
      total: 3,
    );

void main() {
  testWidgets('标题写清题数/待确认/没答案；页没读全才追加页数',
      (WidgetTester tester) async {
    await tester.pumpWidget(host(sample()));
    await tester.tap(find.byKey(const ValueKey<String>('open')));
    await tester.pumpAndSettle();
    final Text title = tester.widget<Text>(
        find.byKey(const ValueKey<String>('paper-preview-title')));
    expect(title.data, '整卷预览 · 2 题 · 待确认 1 · 没答案 0 · 只读到 2/3 页');
    expect(find.byKey(const ValueKey<String>('paper-preview-row-0')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('paper-preview-row-1')), findsOneWidget);
  });

  testWidgets('点面板外面不关闭：取消只走面板里的按钮',
      (WidgetTester tester) async {
    // 真机 2026-12-05：想按顶栏「停止」，手指落在遮罩上，整卷被当成取消丢掉。
    bool? popped;
    await tester.pumpWidget(host(sample(), onPop: (bool? v) => popped = v));
    await tester.tap(find.byKey(const ValueKey<String>('open')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(popped, isNull, reason: '点外面不该有结果，面板也不该关');
    expect(find.byKey(const ValueKey<String>('paper-preview-title')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('paper-preview-cancel')));
    await tester.pumpAndSettle();
    expect(popped, isFalse);
  });

  testWidgets('预览期间按停止：面板自己收起，结果是「没确认」',
      (WidgetTester tester) async {
    // 遮罩盖住顶栏，停止信号是预览期间唯一能到达的出口：面板要替用户
    // 按「未确认」收起来，调用方按 `stop.stopped` 记成「已停止」而不是取消。
    bool? popped;
    final RunStopSignal stop = RunStopSignal();
    await tester.pumpWidget(
        host(sample(), onPop: (bool? v) => popped = v, stop: stop));
    await tester.tap(find.byKey(const ValueKey<String>('open')));
    await tester.pumpAndSettle();
    stop.stop();
    await tester.pumpAndSettle();
    expect(popped, isFalse, reason: '停止等同「没确认」，不是「确认填写」');
    expect(find.byKey(const ValueKey<String>('paper-preview-title')),
        findsNothing);
  });

  testWidgets('复合题拆出的小题不显示成「多读了页」', (WidgetTester tester) async {
    // 真机 2026-12-02：2 页 3 小题时标题写成「3/2 题」，看着像多读了一页。
    final PaperPreview p = PaperPreview.of(
      <SinglePageData>[
        SinglePageData(
            current: 1, total: 2, questions: <QuestionSnapshot>[_q(1), _q(1)]),
        SinglePageData(current: 2, total: 2, questions: <QuestionSnapshot>[_q(2)]),
      ],
      <Answered>[_a(1), _a(1), _a(2)],
      total: 2,
    );

    await tester.pumpWidget(host(p));
    await tester.tap(find.byKey(const ValueKey<String>('open')));
    await tester.pumpAndSettle();
    final Text title = tester.widget<Text>(
        find.byKey(const ValueKey<String>('paper-preview-title')));
    expect(title.data, '整卷预览 · 3 题 · 待确认 0 · 没答案 0');
    expect(find.byKey(const ValueKey<String>('paper-preview-row-2')),
        findsOneWidget);
  });

  testWidgets('点「确认填写」回 true', (WidgetTester tester) async {
    bool? got;
    await tester.pumpWidget(host(sample(), onPop: (bool? v) => got = v));
    await tester.tap(find.byKey(const ValueKey<String>('open')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('paper-preview-fill')));
    await tester.pumpAndSettle();
    expect(got, isTrue);
  });

  testWidgets('点「取消」回 false', (WidgetTester tester) async {
    bool? got;
    await tester.pumpWidget(host(sample(), onPop: (bool? v) => got = v));
    await tester.tap(find.byKey(const ValueKey<String>('open')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('paper-preview-cancel')));
    await tester.pumpAndSettle();
    expect(got, isFalse);
  });

  testWidgets('面板无滑入动画：弹出后一帧即可点「确认填写」',
      (WidgetTester tester) async {
    // 真机验收时「确认填写」要连点几次才生效：面板滑入的 250ms 里按钮在移动，
    // 手指落点打空。这里只推一帧就点，钉住「面板已就位、按钮可点」——
    // 若把 sheetAnimationStyle 改回默认动画，这一帧里按钮还在屏外，点不到。
    bool? got;
    await tester.pumpWidget(host(sample(), onPop: (bool? v) => got = v));
    await tester.tap(find.byKey(const ValueKey<String>('open')));
    await tester.pump(); // 只一帧：动画版这里按钮还在屏幕下方
    await tester.tap(find.byKey(const ValueKey<String>('paper-preview-fill')));
    await tester.pumpAndSettle();
    expect(got, isTrue, reason: '一帧后点击就必须生效，不能靠连点');
  });
}
