// 学习通作业详情页的「答题」入口显隐（v1.0.19，待做清单第 7 条）。
//
// 设置 → 学习通 → 「显示答题入口」默认开；关掉后详情页 AppBar 里的 TextButton
// 整颗不出现。断言用 `detail-answer-entry` 这个 key（答题页入口的唯一标识）。
//
// 详情页主体在测试里注入占位 WebView：`cxHomework` 带 clazzId，`detailUrlOf`
// 拼得出网页地址，走 `_web` 分支，不会碰 `flutter_inappwebview` 的平台通道。
//
// M7.5（2026-12-02）追加后半组：开关本身找得到吗——组页那一行直接写当前状态、
// 开关排在登录状态卡之前。主人当时的原话是「我似乎没发现你那里有关闭答题按钮的选项」，
// 这三条就是把「找不到」钉成回归。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/features/chaoxing/chaoxing_detail_page.dart';
import 'package:qingdan/features/settings/settings_model.dart';
import 'package:qingdan/theme/app_theme.dart';

import 'chaoxing_harness.dart';
import 'settings_page_harness.dart';

void main() {
  Future<void> pumpDetail(WidgetTester tester, {SettingsModel? settings}) async {
    tester.view.physicalSize = const Size(411, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final Widget page = ChaoxingDetailPage(
      task: cxHomework('h1'),
      webView: (BuildContext _, String _, ValueChanged<Uri?> _) =>
          const SizedBox.shrink(),
    );
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: settings == null
          ? page
          : ChangeNotifierProvider<SettingsModel>.value(
              value: settings,
              child: page,
            ),
    ));
    await tester.pump();
  }

  final Finder entry = find.byKey(const ValueKey<String>('detail-answer-entry'));

  testWidgets('没有 SettingsModel 时按默认「显示」处理，不抛 ProviderNotFound',
      (WidgetTester tester) async {
    await pumpDetail(tester, settings: null);
    expect(entry, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('默认开：详情页显示「答题」', (WidgetTester tester) async {
    final SettingsModel model = SettingsModel();
    await pumpDetail(tester, settings: model);
    expect(entry, findsOneWidget);
    expect(find.text('答题'), findsOneWidget);
  });

  testWidgets('关掉开关：详情页不显示「答题」', (WidgetTester tester) async {
    final SettingsModel model = SettingsModel()..showAnswerEntry = false;
    await pumpDetail(tester, settings: model);
    expect(entry, findsNothing);
    expect(find.text('答题'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('在详情页打开状态下改开关，按钮跟着消失', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SettingsModel model =
        SettingsModel(prefs: await SharedPreferences.getInstance());
    await pumpDetail(tester, settings: model);
    expect(entry, findsOneWidget);
    await model.setShowAnswerEntry(false);
    await tester.pump();
    expect(entry, findsNothing);
  });

  // ---- 开关的可见性（M7.5）------------------------------------------------
  //
  // 主人 2026-12-02 反馈「我似乎没发现你那里有关闭答题按钮的选项」：开关其实一直在，
  // 只是藏在「账号与入口」页里、还排在登录状态卡下面。下面三条钉住三件事：
  // 组页那行直接写当前状态、进页后开关在状态卡之前、拨动后组页那行跟着变。

  const String chaoxingRow = 'settings-chaoxing';
  const String showAnswerKey = 'cx-set-show-answer';

  testWidgets('学习通组页：「账号与入口」那行直接写开关状态（默认开）',
      (WidgetTester tester) async {
    final SettingsPageHarness h = await SettingsPageHarness.open();
    await h.pumpNarrow(tester);
    await h.openGroup(tester, 'settings-group-chaoxing');

    expect(find.textContaining('显示答题入口：开'), findsOneWidget,
        reason: '组页这一行要让人不点进去就知道「答题」按钮是显示的');
    expect(find.textContaining('显示答题入口：关'), findsNothing);
  });

  testWidgets('拨动开关后组页那行跟着变成「关」', (WidgetTester tester) async {
    final SettingsPageHarness h = await SettingsPageHarness.open();
    await h.pumpNarrow(tester);
    await h.openGroup(tester, 'settings-group-chaoxing');
    await h.openRow(tester, chaoxingRow);

    await tester.tap(find.byKey(const ValueKey<String>(showAnswerKey)));
    await tester.pumpAndSettle();
    expect(h.settings.showAnswerEntry, isFalse);

    await h.back(tester);
    expect(find.textContaining('显示答题入口：关'), findsOneWidget,
        reason: '退回组页后状态词必须已经是「关」，不能等重进设置页才刷新');
  });

  testWidgets('「账号与入口」页里开关排在登录状态卡之前', (WidgetTester tester) async {
    final SettingsPageHarness h = await SettingsPageHarness.open();
    await h.pumpNarrow(tester);
    await h.openGroup(tester, 'settings-group-chaoxing');
    await h.openRow(tester, chaoxingRow);

    final double switchY =
        tester.getTopLeft(find.byKey(const ValueKey<String>(showAnswerKey))).dy;
    final double statusY = tester
        .getTopLeft(find.byKey(const ValueKey<String>('cx-set-status')))
        .dy;
    expect(switchY, lessThan(statusY),
        reason: '开关埋在登录状态卡下面就是找不到的原因，顺序不许再倒回去');
  });
}
