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

QuestionAnswer _answer(int index, AnswerSourceKind source, {double confidence = 0.95}) =>
    QuestionAnswer(
      index: index,
      qid: 'q$index',
      letters: const <String>['A'],
      blanks: const <String>[],
      confidence: confidence,
      source: source,
    );

/// 低置信度答案：进「待确认」。
QuestionAnswer _low(int index) =>
    _answer(index, AnswerSourceKind.ai, confidence: 0.3);

/// 按答案现算汇总；个别用例要覆盖计数时传参。
AnswerRunResult _result(
  List<QuestionAnswer> answers, {
  int? total,
  int? succeeded,
  int? pending,
  int? failed,
  int inputTokens = 0,
  int outputTokens = 0,
  bool canceled = false,
}) {
  int bucket(int want) => answers
      .where((QuestionAnswer a) =>
          (a.isFailure ? 2 : (a.isLowConfidence ? 1 : 0)) == want)
      .length;
  return AnswerRunResult(
    questions: const <QuestionSnapshot>[],
    answers: answers,
    summary: AnswerSessionSummary(
      total: total ?? answers.length,
      succeeded: succeeded ?? bucket(0),
      pending: pending ?? bucket(1),
      failed: failed ?? bucket(2),
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      startedAt: DateTime(2026, 12, 1, 12, 0),
      finishedAt: DateTime(2026, 12, 1, 12, 1, 23),
    ),
    fillErrors: const <String>[],
    canceled: canceled,
  );
}

Future<void> _pump(
  WidgetTester tester,
  AnswerRunResult result, {
  void Function(int position)? onReveal,
  Future<void> Function(int position)? onReanswer,
}) =>
    tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: AnswerSummaryBar(
          result: result,
          onReveal: onReveal ?? (int _) {},
          onReanswer: onReanswer,
        ),
      ),
    ));

String _summaryText(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const ValueKey<String>('answer-summary-text')))
    .data!;

/// 第二行：来源统计与成本，独占整宽。
///
/// 这行被真机折腾过三轮：第一版跟计数挤第一行，366dp 上「题库 4」被劈开；
/// 第二版挪到第二行但右侧还有按钮组，`tokens` 被挤到第三行；去掉「用时」
/// 也没救——吃掉宽度的是按钮不是字。现在按钮跟计数在第一行，这行没有兄弟。
String _metricsText(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const ValueKey<String>('answer-summary-metrics')))
    .data!;

void main() {
  testWidgets('汇总条列出题库 / AI 各自命中的题数', (WidgetTester tester) async {
    await _pump(
      tester,
      _result(<QuestionAnswer>[
        _answer(1, AnswerSourceKind.bank),
        _answer(2, AnswerSourceKind.bank),
        _answer(3, AnswerSourceKind.ai),
      ], inputTokens: 100, outputTokens: 20),
    );

    expect(
      find.textContaining('成功 3 · 待确认 0 · 失败 0'),
      findsOneWidget,
    );
    // 来源与成本同占第二行，且这一行不跟按钮共享宽度：真机 366dp 上
    // 按钮组吃掉近一半，`tokens` 被挤到第三行（2026-12-02）。
    expect(_metricsText(tester), '题库 2 · AI 1 · 1:23 · 120 tokens');
    expect(_summaryText(tester), isNot(contains('tokens')));
    expect(_summaryText(tester), isNot(contains('题库')));
  });

  testWidgets('366dp 窄屏上来源行不被按钮挤断：只占两行', (WidgetTester tester) async {
    // 真机 HONOR 是 1200×2664 / 524dpi ≈ 366dp 宽。这里按同一逻辑宽度铺一遍，
    // 钉住「按钮在第一行、来源独占第二行」的结构：一旦有人把按钮挪回来
    // 跟 metrics 并排，这行会重新被劈开，而这个用例会红。
    tester.view.physicalSize = const Size(366, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pump(
      tester,
      _result(<QuestionAnswer>[
        for (int i = 1; i <= 4; i++) _answer(i, AnswerSourceKind.bank),
        _answer(5, AnswerSourceKind.ai),
        _answer(6, AnswerSourceKind.ai),
      ], inputTokens: 120),
    );

    final Text metrics = tester.widget<Text>(
        find.byKey(const ValueKey<String>('answer-summary-metrics')));
    expect(metrics.maxLines, isNull, reason: '来源行不该自己限行数来掩盖挤压');
    // 来源行与计数行是兄弟节点，两者都不与按钮同排。
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey<String>('answer-summary-metrics')),
        matching: find.byType(Row),
      ),
      findsNothing,
      reason: '来源行必须在 Column 里独占一行，不能跟按钮并排',
    );
    final Finder countsRow = find.ancestor(
      of: find.byKey(const ValueKey<String>('answer-summary-text')),
      matching: find.byType(Row),
    );
    expect(countsRow, findsOneWidget);
    // 按钮与计数在同一行：找计数行的最近 Row，里面应当有「逐题」。
    expect(
      find.descendant(of: countsRow, matching: find.text('逐题')),
      findsOneWidget,
    );
    // 两行都吃满容器内宽：来源行只要还跟按钮并排，宽度就必然小于计数行。
    // 不查行高——测试字体每个字都是等宽方块，这串在 366dp 上一定会折成两行，
    // 真机上中英文混排才是一行；这里钉的是布局结构，不是字体度量。
    expect(
      tester.getSize(find.byKey(const ValueKey<String>('answer-summary-metrics'))).width,
      tester.getSize(countsRow).width,
    );
  });

  testWidgets('题库一条没命中时也照实写「题库 0」', (WidgetTester tester) async {
    await _pump(tester, _result(<QuestionAnswer>[_answer(1, AnswerSourceKind.ai)]));
    expect(_metricsText(tester), contains('题库 0 · AI 1'));
  });

  testWidgets('待确认 N 能点开：只列低置信度那几题，点一行跳该题',
      (WidgetTester tester) async {
    int revealed = 0;
    await _pump(
      tester,
      _result(<QuestionAnswer>[
        _answer(1, AnswerSourceKind.bank),
        _low(2),
        _low(3),
      ]),
      onReveal: (int i) => revealed = i,
    );

    await tester.tap(find.byKey(const ValueKey<String>('answer-summary-pending')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('answer-pending-title')),
        findsOneWidget);
    expect(find.textContaining('待确认 2 题'), findsOneWidget);
    // 置信度高的那题不在待确认列表里。
    expect(find.byKey(const ValueKey<String>('answer-item-1')), findsNothing);
    expect(find.byKey(const ValueKey<String>('answer-item-2')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('answer-item-3')));
    await tester.pumpAndSettle();
    expect(revealed, 3);
  });

  testWidgets('重答按钮传的是答案在结果里的位置，不是筛后下标',
      (WidgetTester tester) async {
    // 「待确认」列表是筛过的：第 1 题成功、第 2/3 题低置信。若按下标重答，
    // 点第 2 题会去重答完整结果里的第 1 条（答错题）。这里钉住位置口径。
    final List<int> reanswered = <int>[];
    await _pump(
      tester,
      _result(<QuestionAnswer>[
        _answer(1, AnswerSourceKind.bank),
        _low(2),
        _low(3),
      ]),
      onReanswer: (int pos) async => reanswered.add(pos),
    );

    await tester.tap(find.byKey(const ValueKey<String>('answer-summary-pending')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('answer-reanswer-3')));
    await tester.pumpAndSettle();
    expect(reanswered, <int>[2], reason: '第 3 题在完整结果里的位置是 2');
    // 列表随点击关闭，重答不该把人留在弹层里。
    expect(find.byKey(const ValueKey<String>('answer-pending-title')), findsNothing);
  });

  testWidgets('没有 onReanswer 时不显示重答按钮', (WidgetTester tester) async {
    await _pump(tester, _result(<QuestionAnswer>[_answer(1, AnswerSourceKind.ai)]));
    await tester.tap(find.byKey(const ValueKey<String>('answer-summary-list')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('answer-reanswer-1')), findsNothing);
  });

  testWidgets('没有待确认题时不显示这个按钮', (WidgetTester tester) async {
    await _pump(tester, _result(<QuestionAnswer>[_answer(1, AnswerSourceKind.ai)]));
    expect(find.byKey(const ValueKey<String>('answer-summary-pending')),
        findsNothing);
  });

  testWidgets('取消：不报「失败 N」，说算出多少题、一题未填', (WidgetTester tester) async {
    // 2026-12-01 模拟器验收踩过：点「取消」后提示行说「页面一题都没动」，
    // 汇总条却同时写「失败 6」，两句话自相矛盾。
    await _pump(
      tester,
      _result(<QuestionAnswer>[_answer(1, AnswerSourceKind.ai)],
          total: 6,
          succeeded: 0,
          failed: 6,
          inputTokens: 800,
          outputTokens: 34,
          canceled: true),
    );
    final String text = _summaryText(tester);
    expect(text, contains('已取消'));
    // 「算出 N」按结果里实算的题数念，不拿总题数冒充。
    expect(text, contains('算出 1 题'));
    expect(text, contains('一题未填'));
    expect(text, isNot(contains('失败')));
    // token 与用时照旧，取消不影响这轮已经花掉的成本。两者在第二行。
    expect(_metricsText(tester), contains('834 tokens'));
    expect(text, isNot(contains('tokens')));
  });

  testWidgets('求解中途停止再取消：算出数与整卷预览一致', (WidgetTester tester) async {
    // 2026-12-02 真机验收踩过：6 题只算出 2 题就点停止，整卷预览写
    // 「没答案 4」，汇总条却按总题数写「算出 6 题」，同屏两句话对不上。
    await _pump(
      tester,
      _result(<QuestionAnswer>[
        _answer(1, AnswerSourceKind.bank),
        _answer(2, AnswerSourceKind.bank),
        QuestionAnswer.failure(3, 'q3', '已取消，未填写',
            source: AnswerSourceKind.none),
        QuestionAnswer.failure(4, 'q4', '已取消，未填写',
            source: AnswerSourceKind.none),
        QuestionAnswer.failure(5, 'q5', '已取消，未填写',
            source: AnswerSourceKind.none),
        QuestionAnswer.failure(6, 'q6', '已取消，未填写',
            source: AnswerSourceKind.none),
      ],
          total: 6,
          succeeded: 0,
          failed: 6,
          canceled: true),
    );
    final String text = _summaryText(tester);
    expect(text, contains('算出 2 题'));
    expect(text, isNot(contains('算出 6 题')));
  });

  testWidgets('仅题库模式没命中：失败题不算进「AI N」', (WidgetTester tester) async {
    // 2026-12-01 真机验收踩过：只查题库，4 题命中、2 题没命中，
    // 汇总条却写「成功 4 · 失败 2 · 题库 4 · AI 2」——那 2 题根本没发模型请求，
    // 逐题列表自己写的是「题库未命中，且没有配置 AI 兜底」。
    QuestionAnswer miss(int index) =>
        QuestionAnswer.failure(index, 'q$index', '题库未命中，且没有配置 AI 兜底')
            .withSource(AnswerSourceKind.none);
    await _pump(
      tester,
      _result(<QuestionAnswer>[
        for (int i = 1; i <= 4; i++) _answer(i, AnswerSourceKind.bank),
        miss(5),
        miss(6),
      ]),
    );
    expect(_summaryText(tester), contains('成功 4 · 待确认 0 · 失败 2'));
    expect(_metricsText(tester), contains('题库 4 · AI 0'));
  });
}
