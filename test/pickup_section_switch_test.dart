/// 设置 · 取件码 → 「在底部导航显示「取件」页」这个开关的两半行为。
///
/// 一半是落盘（关掉后重启仍是 4 格），另一半是**当前正停在取件页签时**要退回
/// 清单并说一句：否则用户会停在一个已经从导航里消失的页上，找不到出口。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';

import 'package:qingdan/application/app_services.dart';
import 'package:qingdan/application/task_list_use_case.dart';
import 'package:qingdan/data/migrations.dart';
import 'package:qingdan/features/pickup/pickup_model.dart';
import 'package:qingdan/features/settings/pickup_section.dart';
import 'package:qingdan/features/shell/shell_tab.dart';
import 'package:qingdan/features/shell/sidebar/sidebar_model.dart';
import 'package:qingdan/theme/app_theme.dart';

Future<PickupModel> _model({bool showAsTab = true}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    PickupModel.kShowAsTabKey: showAsTab,
  });
  final PickupModel m = PickupModel(prefs: await SharedPreferences.getInstance());
  await m.load();
  return m;
}

Future<void> _pump(
  WidgetTester tester,
  PickupModel model, {
  SidebarModel? sidebar,
}) async {
  tester.view.physicalSize = const Size(720, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(MultiProvider(
    providers: <SingleChildWidget>[
      ChangeNotifierProvider<PickupModel>.value(value: model),
      if (sidebar != null)
        ChangeNotifierProvider<SidebarModel>.value(value: sidebar),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: const PickupSection(),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Finder get _switch => find.byKey(const ValueKey<String>('pickup-show-as-tab'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 真库只为了给 `SidebarModel` 一个 `TaskListUseCase`（本文件不读写任务）。
  // 必须在 `testWidgets` 之外开：sqflite_ffi 的异步走真 IO，落在 FakeAsync
  // 区里永不完成，整条用例会挂到超时（照 `mobile_nav_harness` 的做法）。
  late Database db;
  late SidebarModel sidebar;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: kLatestSchemaVersion,
        onCreate: (Database db, int version) =>
            runMigrations(db, fromVersion: 0, toVersion: version),
      ),
    );
    sidebar = SidebarModel(listUseCase: TaskListUseCase(AppServices(db: db)));
  });

  tearDown(() async => db.close());

  testWidgets('开关默认反映持久化值；关掉后落盘为 false',
      (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    expect(tester.widget<SwitchListTile>(_switch).value, isTrue);

    await tester.tap(_switch);
    await tester.pumpAndSettle();

    expect(model.showAsTab, isFalse);
    expect(tester.widget<SwitchListTile>(_switch).value, isFalse);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(PickupModel.kShowAsTabKey), isFalse);
  });

  testWidgets('正停在取件页签时关掉：切回清单并提示「已从底部导航移除」',
      (WidgetTester tester) async {
    final PickupModel model = await _model();
    sidebar.selectTab(ShellTab.pickup);
    await _pump(tester, model, sidebar: sidebar);

    await tester.tap(_switch);
    await tester.pumpAndSettle();

    expect(sidebar.tab, ShellTab.tasks);
    expect(find.text('已从底部导航移除'), findsOneWidget);
  });

  testWidgets('不在取件页签时关掉：只落盘，不打扰用户',
      (WidgetTester tester) async {
    final PickupModel model = await _model();
    sidebar.selectTab(ShellTab.course);
    await _pump(tester, model, sidebar: sidebar);

    await tester.tap(_switch);
    await tester.pumpAndSettle();

    expect(model.showAsTab, isFalse);
    expect(sidebar.tab, ShellTab.course, reason: '用户没停在取件页，不该被挪走');
    expect(find.text('已从底部导航移除'), findsNothing);
  });

  testWidgets('没有导航模型（桌面对话框里）也能关掉，只落盘不炸',
      (WidgetTester tester) async {
    final PickupModel model = await _model();
    await _pump(tester, model);

    await tester.tap(_switch);
    await tester.pumpAndSettle();

    expect(model.showAsTab, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('打开开关：只落盘，不主动切页签', (WidgetTester tester) async {
    final PickupModel model = await _model(showAsTab: false);
    sidebar.selectTab(ShellTab.course);
    await _pump(tester, model, sidebar: sidebar);

    await tester.tap(_switch);
    await tester.pumpAndSettle();

    expect(model.showAsTab, isTrue);
    expect(sidebar.tab, ShellTab.course);
    expect(find.text('已从底部导航移除'), findsNothing);
  });
}
