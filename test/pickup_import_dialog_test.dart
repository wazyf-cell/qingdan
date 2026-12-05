/// 设置 · 取件码 → 导入弹窗的两个「插入模板」。
///
/// 钉住两件事：空框点一下得到一份能直接导入的骨架；非空框点第二下仍然是一份
/// **合法** JSON（两段 `{"schema":1,…}` 直接换行拼接会让导入整体失败）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/pickup_import.dart';
import 'package:qingdan/domain/pickup_sites.dart';
import 'package:qingdan/features/settings/pickup_import_dialog.dart';
import 'package:qingdan/theme/app_theme.dart';

Future<String?> _openAndGet(WidgetTester tester) async {
  String? result;
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: Builder(
        builder: (BuildContext context) => TextButton(
          onPressed: () async {
            result = await showPickupImportDialog(context);
          },
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return result;
}

String _text(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(const ValueKey<String>('pickup-import-text')))
    .controller!
    .text;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('两个「插入模板」按钮都在，标题按组给', (WidgetTester tester) async {
    await _openAndGet(tester);

    expect(find.text('粘贴站点 JSON'), findsOneWidget);
    for (final PickupGroup group in PickupGroup.values) {
      expect(find.byKey(ValueKey<String>('pickup-insert-${group.name}')),
          findsOneWidget);
      expect(find.text('插入${group.title}模板'), findsOneWidget);
    }
  });

  testWidgets('空框点「插入取件码模板」：整段填成可导入的骨架',
      (WidgetTester tester) async {
    await _openAndGet(tester);

    await tester.tap(
        find.byKey(const ValueKey<String>('pickup-insert-pickup')));
    await tester.pumpAndSettle();

    final String text = _text(tester);
    expect(text, pickupSiteTemplateJson(PickupGroup.pickup));

    final PickupImportResult parsed = parsePickupSitesJson(text);
    expect(parsed.errors, isEmpty);
    expect(parsed.sites.single.group, PickupGroup.pickup);
  });

  testWidgets('有内容再插另一组：仍是一份合法 JSON，两条都在',
      (WidgetTester tester) async {
    await _openAndGet(tester);

    await tester.tap(
        find.byKey(const ValueKey<String>('pickup-insert-pickup')));
    await tester.pumpAndSettle();
    await tester.tap(
        find.byKey(const ValueKey<String>('pickup-insert-pending')));
    await tester.pumpAndSettle();

    final PickupImportResult parsed = parsePickupSitesJson(_text(tester));
    expect(parsed.errors, isEmpty, reason: '拼接后必须还是合法 JSON');
    expect(parsed.sites, hasLength(2));
    expect(parsed.sites.map((PickupSite s) => s.group),
        <PickupGroup>[PickupGroup.pickup, PickupGroup.pending]);
    // id 不能撞：撞了第二条会被解析器当重复条跳过。
    expect(parsed.sites.map((PickupSite s) => s.id).toSet(), hasLength(2));
  });

  testWidgets('同一组连点两次：追加成两条，id 自动编号不互相吞',
      (WidgetTester tester) async {
    await _openAndGet(tester);

    await tester.tap(
        find.byKey(const ValueKey<String>('pickup-insert-pickup')));
    await tester.pumpAndSettle();
    await tester.tap(
        find.byKey(const ValueKey<String>('pickup-insert-pickup')));
    await tester.pumpAndSettle();

    final PickupImportResult parsed = parsePickupSitesJson(_text(tester));
    expect(parsed.errors, isEmpty);
    expect(parsed.sites, hasLength(2));
    expect(parsed.sites.map((PickupSite s) => s.id),
        <String>['my_station', 'my_station_2']);
  });

  testWidgets('框里已有坏 JSON：提示且不覆盖用户写的东西',
      (WidgetTester tester) async {
    await _openAndGet(tester);

    await tester.enterText(
        find.byKey(const ValueKey<String>('pickup-import-text')), '{写了一半');
    await tester.tap(
        find.byKey(const ValueKey<String>('pickup-insert-pickup')));
    await tester.pumpAndSettle();

    expect(_text(tester), '{写了一半');
    expect(find.textContaining('解析不了'), findsOneWidget);
  });

  testWidgets('点「导入」把原文交回调用方，点「取消」给 null',
      (WidgetTester tester) async {
    String? result;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () async {
              result = await showPickupImportDialog(context);
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(
        find.byKey(const ValueKey<String>('pickup-insert-pending')));
    await tester.pumpAndSettle();
    await tester.tap(
        find.byKey(const ValueKey<String>('pickup-import-confirm')));
    await tester.pumpAndSettle();
    expect(result, pickupSiteTemplateJson(PickupGroup.pending));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });
}
