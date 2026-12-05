/// 设置 · 取件码 → 站点清单：7 条内置要真的画出来，自建能删、内置删不动。
///
/// 用户的原话是「你要显示那 7 个站点啊」，所以这里逐条认 key，不认条数——
/// 只断言「有 7 行」的话，7 行全渲染成同一个站点也能过。
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/pickup_sites.dart';
import 'package:qingdan/features/pickup/pickup_model.dart';
import 'package:qingdan/features/settings/pickup_site_list.dart';
import 'package:qingdan/theme/app_theme.dart';

/// 内置 7 条的 id，顺序照抄 `kPickupSites`。
const List<String> _ids = <String>[
  'cainiao',
  'taobao',
  'pinduoduo',
  'taobao_pending',
  'pinduoduo_pending',
  'jd',
  'xhs',
];

String _sitesJson(String id, {String group = 'pickup', String label = '我的驿站'}) =>
    jsonEncode(<String, Object?>{
      'schema': 1,
      'sites': <Map<String, Object?>>[
        <String, Object?>{
          'id': id,
          'group': group,
          'label': label,
          'package': 'com.example.$id',
          'web': 'https://example.com/$id',
          'deepLinks': <String>['$id://open'],
          'color': '#445566',
        },
      ],
    });

Future<PickupModel> _model() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final PickupModel m = PickupModel(prefs: await SharedPreferences.getInstance());
  await m.load();
  return m;
}

/// `PickupSiteList` 自己不监听模型（重建由设置页的 `context.watch` 触发），
/// 所以这里用 `Consumer` 补上那一层，否则导入完界面不会更新。
Future<void> _pump(WidgetTester tester, PickupModel? model) async {
  tester.view.physicalSize = const Size(720, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final Widget app = MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Consumer<PickupModel?>(
          builder: (BuildContext context, PickupModel? m, Widget? _) =>
              PickupSiteList(model: m),
        ),
      ),
    ),
  );
  await tester.pumpWidget(model == null
      ? app
      : ChangeNotifierProvider<PickupModel>.value(value: model, child: app));
  await tester.pumpAndSettle();
}

Finder _row(String id) => find.byKey(ValueKey<String>('pickup-site-$id'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('7 条内置全部渲染，分两组，全部标「内置」且没有删除按钮',
      (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    for (final String id in _ids) {
      expect(_row(id), findsOneWidget, reason: '缺站点 $id');
    }
    expect(find.byKey(const ValueKey<String>('pickup-group-pickup')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pickup-group-pending')),
        findsOneWidget);
    expect(find.text('内置'), findsNWidgets(_ids.length));
    expect(find.text('自建'), findsNothing);
    for (final String id in _ids) {
      expect(find.byKey(ValueKey<String>('pickup-delete-$id')), findsNothing,
          reason: '内置站点不该能删：$id');
    }
  });

  testWidgets('每行带「用途 · 网页兜底域名」，不是只有平台名',
      (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    final PickupSite cainiao =
        kPickupSites.firstWhere((PickupSite s) => s.id == 'cainiao');
    expect(find.text('${cainiao.hint} · 网页兜底 ${cainiao.webHost}'),
        findsOneWidget);
  });

  testWidgets('导入自建站点：标「自建」、带删除按钮，删掉后整行消失',
      (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    await model.importSites(_sitesJson('mystation', label: '楼下驿站'));
    await tester.pumpAndSettle();

    expect(_row('mystation'), findsOneWidget);
    expect(find.text('楼下驿站'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pickup-delete-mystation')),
        findsOneWidget);
    expect(find.text('自建'), findsOneWidget);
    expect(find.text('内置'), findsNWidgets(_ids.length));

    await tester.tap(
        find.byKey(const ValueKey<String>('pickup-delete-mystation')));
    await tester.pumpAndSettle();

    expect(_row('mystation'), findsNothing);
    expect(find.text('自建'), findsNothing);
    expect(model.sites, hasLength(_ids.length));
  });

  testWidgets('覆盖内置同 id：原位置换文案并标「自建」，删掉后回落到内置原文',
      (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    final PickupSite original =
        kPickupSites.firstWhere((PickupSite s) => s.id == 'cainiao');
    await model.importSites(_sitesJson('cainiao', label: '菜鸟新入口'));
    await tester.pumpAndSettle();

    expect(find.text('菜鸟新入口'), findsOneWidget);
    expect(find.text(original.label), findsNothing);
    expect(find.byKey(const ValueKey<String>('pickup-delete-cainiao')),
        findsOneWidget);

    // 顺序不变：覆盖项留在原来那一格，不跳到列表最后。
    expect(model.sites.first.id, 'cainiao');

    await tester.tap(find.byKey(const ValueKey<String>('pickup-delete-cainiao')));
    await tester.pumpAndSettle();

    expect(find.text(original.label), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pickup-delete-cainiao')),
        findsNothing);
  });

  testWidgets('没有 PickupModel 也按内置 7 条渲染（纯 UI 装配不白屏）',
      (WidgetTester tester) async {
    await _pump(tester, null);

    for (final String id in _ids) {
      expect(_row(id), findsOneWidget, reason: '缺站点 $id');
    }
    expect(tester.takeException(), isNull);
  });
}
