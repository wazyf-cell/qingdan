/// 设置 · 取件码节：三档选择、站点计数、导入弹窗、恢复内置的可用性。
///
/// 这一节是唯一能改策略与站点的地方，弹层本身保持只读——所以这里的
/// 「改了之后模型真的变了」比样式更重要。
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/pickup_route.dart';
import 'package:qingdan/domain/pickup_sites.dart';
import 'package:qingdan/features/pickup/pickup_model.dart';
import 'package:qingdan/features/settings/pickup_section.dart';
import 'package:qingdan/theme/app_theme.dart';

/// 一条可导入的站点，省得每个用例都写全十个字段。
String _sitesJson(String id, {String label = '我的驿站'}) => jsonEncode(
      <String, Object?>{
        'schema': 1,
        'sites': <Map<String, Object?>>[
          <String, Object?>{
            'id': id,
            'group': 'pickup',
            'label': label,
            'package': 'com.example.$id',
            'web': 'https://example.com/$id',
            'deepLinks': <String>['$id://open'],
            'color': '#445566',
          },
        ],
      },
    );

Future<PickupModel> _model() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final PickupModel m = PickupModel(prefs: await SharedPreferences.getInstance());
  await m.load();
  return m;
}

Future<void> _pump(
  WidgetTester tester,
  PickupModel model, {
  bool showTitle = true,
}) async {
  tester.view.physicalSize = const Size(720, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(ChangeNotifierProvider<PickupModel>.value(
    value: model,
    child: MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: PickupSection(showTitle: showTitle),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

String _countText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey<String>('pickup-site-count'))).data!;

String _hintText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey<String>('pickup-mode-hint'))).data!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('三档 chip 都在，当前档选中，提示跟着档位走', (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    for (final PickupRouteMode m in PickupRouteMode.values) {
      expect(find.byKey(ValueKey<String>('pickup-mode-${m.name}')),
          findsOneWidget,
          reason: m.name);
    }
    expect(_hintText(tester), PickupRouteMode.auto.hint);

    await tester.tap(
        find.byKey(const ValueKey<String>('pickup-mode-browserOnly')));
    await tester.pumpAndSettle();

    expect(model.routeMode, PickupRouteMode.browserOnly);
    expect(_hintText(tester), PickupRouteMode.browserOnly.hint);
    final ChoiceChip chip = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey<String>('pickup-mode-browserOnly')));
    expect(chip.selected, isTrue);
  });

  testWidgets('点已选中的档不会改档位（不会来回抖）', (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    int notified = 0;
    model.addListener(() => notified++);
    await tester
        .tap(find.byKey(const ValueKey<String>('pickup-mode-auto')));
    await tester.pumpAndSettle();

    expect(model.routeMode, PickupRouteMode.auto);
    expect(notified, 0);
  });

  testWidgets('站点计数：无自定义时只说内置条数', (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    expect(_countText(tester), contains('内置 ${kPickupSites.length} 条'));
    expect(_countText(tester), isNot(contains('自建')));
  });

  testWidgets('导入弹窗：粘贴 JSON → 确认 → 计数带上自建条数',
      (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    await tester.tap(find.byKey(const ValueKey<String>('pickup-import')));
    await tester.pumpAndSettle();
    expect(find.text('粘贴站点 JSON'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey<String>('pickup-import-text')),
        _sitesJson('mystation'));
    await tester.tap(find.byKey(const ValueKey<String>('pickup-import-confirm')));
    await tester.pumpAndSettle();

    expect(model.hasCustomSites, isTrue);
    expect(model.sites.last.id, 'mystation');
    expect(_countText(tester),
        contains('内置 ${kPickupSites.length + 1} 条'));
    expect(_countText(tester), contains('自建 1 条'));
    expect(find.textContaining('已合并 1 条'), findsOneWidget,
        reason: '导入结果要有一句回执');
  });

  testWidgets('弹窗里取消：什么都不改', (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    await tester.tap(find.byKey(const ValueKey<String>('pickup-import')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey<String>('pickup-import-text')),
        _sitesJson('cancelled'));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(model.hasCustomSites, isFalse);
    expect(model.sites, hasLength(kPickupSites.length));
  });

  testWidgets('粘了坏 JSON：提示「原有设置没动」，模型不变',
      (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    await tester.tap(find.byKey(const ValueKey<String>('pickup-import')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey<String>('pickup-import-text')),
        '{坏掉的 json');
    await tester.tap(find.byKey(const ValueKey<String>('pickup-import-confirm')));
    await tester.pumpAndSettle();

    expect(find.textContaining('没解析出站点'), findsOneWidget);
    expect(model.hasCustomSites, isFalse);
  });

  testWidgets('恢复内置：没有自定义时禁用，导入后可用且能点',
      (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    OutlinedButton reset() => tester.widget<OutlinedButton>(
        find.byKey(const ValueKey<String>('pickup-reset')));

    expect(reset().onPressed, isNull, reason: '没有自定义站点时不该能点');

    await model.importSites(_sitesJson('gone'));
    await tester.pumpAndSettle();
    expect(reset().onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey<String>('pickup-reset')));
    await tester.pumpAndSettle();

    expect(model.hasCustomSites, isFalse);
    expect(model.sites, hasLength(kPickupSites.length));
    expect(reset().onPressed, isNull);
  });

  testWidgets('showTitle=false 时不出标题（分组页里由外层给标题）',
      (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model, showTitle: false);

    // 「取件码」这三个字现在也出现在分组标题里（内置站点的 group.title），
    // 所以这里认节标题的 key，而不是认文本。
    expect(find.byKey(const ValueKey<String>('pickup-section-title')),
        findsNothing);
    expect(find.byKey(const ValueKey<String>('pickup-group-pickup')),
        findsOneWidget);
    expect(find.text('打开方式'), findsOneWidget);
  });

  testWidgets('没有 PickupModel 也能渲染（纯 UI 场景按默认档，不白屏）',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(720, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: const Scaffold(
        body: SingleChildScrollView(child: PickupSection()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(_hintText(tester), PickupRouteMode.auto.hint);
    expect(tester.takeException(), isNull);
  });
}
