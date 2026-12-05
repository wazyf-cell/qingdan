/// 设置 · 外观 → 「手机默认打开的页面」里的「取件」选项。
///
/// 取件默认不是底部页签，所以它只在「在底部导航显示取件页」打开后才出现在这一排；
/// 关掉时若默认页还停在取件，要退回清单，否则下次开机会停在一个不存在的页签上。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/features/pickup/pickup_model.dart';
import 'package:qingdan/features/settings/appearance_section.dart';
import 'package:qingdan/features/settings/settings_model.dart';
import 'package:qingdan/features/shell/shell_tab.dart';
import 'package:qingdan/theme/app_theme.dart';
import 'package:qingdan/theme/theme_mode_model.dart';

class _Env {
  late SettingsModel settings;
  late PickupModel pickup;
}

Future<_Env> _env() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final _Env e = _Env();
  e.settings = SettingsModel(prefs: prefs);
  await e.settings.load();
  e.pickup = PickupModel(prefs: prefs);
  await e.pickup.load();
  return e;
}

Future<void> _pump(WidgetTester tester, _Env e) async {
  tester.view.physicalSize = const Size(720, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(MultiProvider(
    providers: <SingleChildWidget>[
      ChangeNotifierProvider<ThemeModeModel>.value(
          value: ThemeModeModel(ThemeMode.system)),
      ChangeNotifierProvider<SettingsModel>.value(value: e.settings),
      ChangeNotifierProvider<PickupModel>.value(value: e.pickup),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      home: const Scaffold(
        body: SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: AppearanceSection(),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

List<String> _segmentLabels(WidgetTester tester) {
  final SegmentedButton<ShellTab> button = tester
      .widget<SegmentedButton<ShellTab>>(
          find.byKey(const ValueKey<String>('settings-default-tab')));
  return <String>[
    for (final ButtonSegment<ShellTab> s in button.segments)
      (s.label! as Text).data!,
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('开关关着：默认页只有 3 个选项，没有「取件」也没有解释',
      (WidgetTester tester) async {
    final _Env e = await _env();
    await _pump(tester, e);

    expect(_segmentLabels(tester), <String>['清单', '学习通', '课表']);
    expect(
        find.byKey(
            const ValueKey<String>('settings-default-tab-pickup-hint')),
        findsNothing);
  });

  testWidgets('开关打开：「取件」出现在默认页选项里并带一句解释',
      (WidgetTester tester) async {
    final _Env e = await _env();
    await e.pickup.setShowAsTab(true);
    await _pump(tester, e);

    expect(_segmentLabels(tester), <String>['清单', '学习通', '课表', '取件']);
    expect(
        find.byKey(
            const ValueKey<String>('settings-default-tab-pickup-hint')),
        findsOneWidget);
  });

  testWidgets('开关打开时可以把默认页设成「取件」，并落盘',
      (WidgetTester tester) async {
    final _Env e = await _env();
    await e.pickup.setShowAsTab(true);
    await _pump(tester, e);

    await tester.tap(find.text('取件'));
    await tester.pumpAndSettle();

    expect(e.settings.defaultTab, ShellTab.pickup);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SettingsModel.kDefaultTabKey), 'pickup');
  });

  testWidgets('默认页是「取件」时关掉开关：退回清单（帧末生效）',
      (WidgetTester tester) async {
    final _Env e = await _env();
    await e.pickup.setShowAsTab(true);
    // 走运行时设置：`load()` 只认 kDefaultTabChoices，从 prefs 读不回 pickup。
    await e.settings.setDefaultTab(ShellTab.pickup);
    await _pump(tester, e);
    expect(e.settings.defaultTab, ShellTab.pickup);

    await e.pickup.setShowAsTab(false);
    await tester.pumpAndSettle();

    expect(e.settings.defaultTab, ShellTab.tasks);
    expect(_segmentLabels(tester), <String>['清单', '学习通', '课表']);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SettingsModel.kDefaultTabKey), 'tasks');
  });
}
