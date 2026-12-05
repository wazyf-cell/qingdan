/// 关掉「显示答题入口」之后**对原来的用法零影响**（M7.5 Q11，主人原话：
/// 「你必须考虑我关了答题按钮后对我原来的没有什么影响」）。
///
/// 关掉的只有详情页 AppBar 那一颗「答题」，其余三样必须原样：
/// 1. 「在网页中作答 / 看原图」照旧在、照旧能点（key `detail-open-web` 一个字不动）；
/// 2. 那一行定位说明照旧在（`detail-open-web-hint`），但不再提「答题」——
///    那颗按钮已经不在屏幕上，文案不许指着空气；
/// 3. 正文与题数摘要照常渲染（`PaperMetaLine` 的缓存行照常出现，只去掉
///    「点「答题」按顺序作答」这半句）。
///
/// 载体是原生详情一屏：需要 `ChaoxingModel` 的假正文（`FakeChaoxingClient.workDetail`）
/// 才会走 `_native`，否则一律退网页兜底，断言不到上面三样。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import 'package:qingdan/features/chaoxing/chaoxing_detail_page.dart';
import 'package:qingdan/features/chaoxing/chaoxing_model.dart';
import 'package:qingdan/features/settings/settings_model.dart';
import 'package:qingdan/import/chaoxing/chaoxing_models.dart';
import 'package:qingdan/import/chaoxing/chaoxing_work_detail.dart';
import 'package:qingdan/theme/app_theme.dart';

import 'chaoxing_harness.dart';

const String _entry =
    'https://mooc1-api.chaoxing.com/mooc-ans/android/mtaskmsgspecial'
    '?taskrefId=1&courseId=2&clazzId=3&type=work&enc_task=deadbeef';

const String _stem = '合成题干：这一行用来确认正文照常渲染。';

ChaoxingWorkDetail _detail() => const ChaoxingWorkDetail(<ChaoxingQuestion>[
      ChaoxingQuestion(index: 1, type: '单选题', text: _stem),
    ]);

/// 打开详情页并停在原生一屏；`showAnswerEntry` 决定「答题」入口在不在。
Future<ChaoxingHarness> _open(
  WidgetTester tester, {
  required bool showAnswerEntry,
  Map<String, Object> seed = const <String, Object>{},
}) async {
  tester.view.physicalSize = const Size(411, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final ChaoxingHarness h = ChaoxingHarness();
  await h.start(seed: seed);
  // 必须在 pumpWidget 之前摆好：详情页第一帧就去取正文。
  h.client.workDetail = _detail();

  final SettingsModel settings =
      SettingsModel(prefs: h.prefs)..showAnswerEntry = showAnswerEntry;
  final ChaoxingTask task = cxHomework('h1', entryUrl: _entry);

  await tester.pumpWidget(MultiProvider(
    providers: <SingleChildWidget>[
      ChangeNotifierProvider<SettingsModel>.value(value: settings),
      ChangeNotifierProvider<ChaoxingModel>.value(value: h.model),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      home: ChaoxingDetailPage(
        task: task,
        webView: (BuildContext _, String _, ValueChanged<Uri?> _) =>
            const SizedBox.expand(key: ValueKey<String>('fake-web')),
        answerWebView: (BuildContext _, String url, _) =>
            SizedBox.expand(key: ValueKey<String>('fake-answer:$url')),
      ),
    ),
  ));
  // 取正文要两次 await；题数缓存再多一跳。
  await tester.pumpAndSettle();
  return h;
}

void main() {
  final Finder answerEntry =
      find.byKey(const ValueKey<String>('detail-answer-entry'));
  final Finder openWeb =
      find.byKey(const ValueKey<String>('detail-open-web'));
  final Finder openWebHint =
      find.byKey(const ValueKey<String>('detail-open-web-hint'));
  final Finder paperMeta =
      find.byKey(const ValueKey<String>('detail-paper-meta'));
  final Finder nativeList =
      find.byKey(const ValueKey<String>('detail-native'));

  testWidgets('开关打开：答题入口在，原生一屏照常', (WidgetTester tester) async {
    await _open(tester, showAnswerEntry: true);

    expect(nativeList, findsOneWidget, reason: '正文没抽出来就走网页兜底了');
    expect(answerEntry, findsOneWidget);
    expect(openWeb, findsOneWidget);
    expect(find.text(_stem), findsOneWidget);
  });

  testWidgets('开关关掉：只少「答题」，在网页中作答 / 看原图照旧在',
      (WidgetTester tester) async {
    await _open(tester, showAnswerEntry: false);

    expect(answerEntry, findsNothing, reason: '这是唯一该消失的东西');
    expect(openWeb, findsOneWidget, reason: '用户原话：关了答题按钮不能影响原来的用法');
    expect(find.text('在网页中作答 / 看原图'), findsOneWidget);
    expect(openWebHint, findsOneWidget);
    expect(find.text(_stem), findsOneWidget);
  });

  testWidgets('开关关掉：题数摘要照常显示缓存值，只去掉「点答题」那半句',
      (WidgetTester tester) async {
    await _open(
      tester,
      showAnswerEntry: false,
      seed: <String, Object>{'cx-paper-total:h1': '{"total":7,"subjective":1}'},
    );

    expect(answerEntry, findsNothing);
    expect(paperMeta, findsOneWidget);
    expect(find.text('整卷 7 题（主观 1）'), findsOneWidget,
        reason: '开关只管入口显隐，不该把题数摘要一起藏掉');
    expect(find.text('整卷 7 题（主观 1） · 点「答题」按顺序作答'), findsNothing,
        reason: '入口已经不在，不能再让人去点「答题」');
  });

  testWidgets('开关打开：题数摘要带着「点答题」的那半句', (WidgetTester tester) async {
    await _open(
      tester,
      showAnswerEntry: true,
      seed: <String, Object>{'cx-paper-total:h1': '{"total":7,"subjective":1}'},
    );

    expect(find.text('整卷 7 题（主观 1） · 点「答题」按顺序作答'), findsOneWidget);
  });

  testWidgets('开关关掉：没缓存时整行不出现，不留指向空气的引导语',
      (WidgetTester tester) async {
    await _open(tester, showAnswerEntry: false);

    expect(answerEntry, findsNothing);
    expect(paperMeta, findsNothing);
    expect(find.text('点「答题」查看整卷题数'), findsNothing);
  });

  testWidgets('开关关掉：定位说明还在，但不再提「答题」',
      (WidgetTester tester) async {
    await _open(tester, showAnswerEntry: false);

    expect(openWebHint, findsOneWidget);
    final String hint = tester.widget<Text>(openWebHint).data!;
    expect(hint, contains('想自己翻原网页、看题目原图时，用下面的按钮。'));
    expect(hint, isNot(contains('答题按右上角')));
  });

  testWidgets('「在网页中作答 / 看原图」关掉开关后仍然可点',
      (WidgetTester tester) async {
    await _open(tester, showAnswerEntry: false);

    await tester.tap(openWeb);
    await tester.pumpAndSettle();
    // 点下去退回网页兜底：说明回调真的接上了，不是只剩一个死按钮。
    expect(find.byKey(const ValueKey<String>('fake-web')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
