import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';

import 'package:qingdan/features/shell/mobile_top_bar.dart';
import 'package:qingdan/features/shell/sidebar/sync_slot.dart';

import 'mobile_nav_harness.dart';

/// 窄屏 56dp 顶栏（`mobile_top_bar.dart`）。
///
/// 原本钉的是「不许有点了没反应的死图标」：顶栏挂过一颗
/// `IconButton(onPressed: null, tooltip: '搜索')`，而 F10 当时只有数据层。
/// 批 3① 把搜索真正做出来之后，这条定案换了形状，但**结论没变**：
///
/// - 顶栏本身仍然**不许**再挂放大镜——搜索入口在清单页页头（窄屏 `tasks_bar.dart`
///   的 `btn-search`、桌面 `task_list_pane.dart` 的标题行），顶栏挂第二颗只会
///   出现两个入口。
/// - 但入口必须**活着**：`btn-search` 存在且 `onPressed != null`，不再是摆设。
///
/// 排版那条照旧：标题 + 同步状态槽两样都在，411 与 1280 各 pump 一次
/// （1280 那一遍是**反向**确认：桌面形态根本不该出现 MobileTopBar）。
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late MobileNavHarness h;

  setUp(() async {
    h = await MobileNavHarness.open();
  });

  tearDown(() async => h.close());

  /// 搜索入口必须是「按得动」的：死图标正是这个文件存在的原因。
  void expectLiveSearchEntry(WidgetTester tester) {
    final Finder entry = find.byKey(const ValueKey<String>('btn-search'));
    expect(entry, findsOneWidget, reason: 'F10 搜索入口应当只有一个（批 3①）');
    expect(tester.widget<IconButton>(entry).onPressed, isNotNull,
        reason: '入口存在却按不动 = 又回到了「点了没反应」');
  }

  testWidgets('窄屏顶栏不挂第二颗放大镜，清单页页头的搜索入口活着', (tester) async {
    await h.pumpAtWidth(tester, 411);

    expect(find.byType(MobileTopBar), findsOneWidget,
        reason: '411dp 走的就是窄屏壳，顶栏得在');
    // 顶栏（`MobileTopBar`）内部不许再出现放大镜；页头的那个是唯一入口。
    expect(
        find.descendant(
            of: find.byType(MobileTopBar),
            matching: find.byIcon(Icons.search)),
        findsNothing,
        reason: '入口放在清单页页头，顶栏再挂一颗就是两个入口');
    expectLiveSearchEntry(tester);
    // 排版没塌：页标题 + 同步状态槽两样照旧渲染。
    expect(topBarTitle, findsOneWidget);
    expect(titleOf(tester, topBarTitle), isNotEmpty);
    expect(find.byType(SyncSlot), findsOneWidget,
        reason: '同步状态槽是 M5 从抽屉提到顶栏的，加搜索入口不能顺手把它挤掉');
    expect(tester.takeException(), isNull, reason: '顶栏不得有 RenderFlex 溢出');
  });

  testWidgets('桌面 1280：没有窄屏顶栏，搜索入口在清单标题行且可用', (tester) async {
    await h.pumpAtWidth(tester, 1280);

    expect(find.byType(MobileTopBar), findsNothing,
        reason: '≥720dp 不用窄屏壳，顶栏不该出现');
    expectLiveSearchEntry(tester);
    expect(tester.takeException(), isNull);
  });
}
