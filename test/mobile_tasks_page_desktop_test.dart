import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tasks_harness.dart';

/// 清单页在**宽屏**与「窄屏不该有的东西」这两条边界上的回归。
///
/// 与 `mobile_tasks_page_test.dart` 同一套环境（`tasks_harness.dart`），拆开只为
/// 守住单文件 300 行：那边是窄屏交互，这里是「桌面三栏没被牵连」的反向断言。
void main() {
  TasksHarness.boot();

  late TasksHarness h;
  setUp(() async {
    h = TasksHarness();
    await h.start();
  });
  tearDown(() => h.stop());

  testWidgets('窄屏不再自绘标题行与手动同步图标（同步入口归顶栏状态槽）',
      (WidgetTester tester) async {
    await h.pumpAtWidth(tester, 411);

    expect(h.key('paneTitle'), findsNothing);
    // `_ManualSyncButton` 的两个图标：清单页自带页头后不该再出现，
    // 否则同步入口在 56dp 顶栏与页内各来一遍。
    expect(find.byIcon(Icons.sync_outlined), findsNothing);
    expect(find.byIcon(Icons.sync), findsNothing);
  });

  testWidgets('1280dp 桌面三栏不受影响：标题行仍在列表区，无清单页页头',
      (WidgetTester tester) async {
    await h.pumpAtWidth(tester, 1280);

    expect(h.key('paneTitle'), findsOneWidget);
    expect(h.textOf(tester, 'paneTitle'), '今天');
    // 四按钮与「全部清单」首行都是窄屏专属，桌面一套组件没被牵连。
    expect(h.key('btn-lists'), findsNothing);
    expect(h.key('btn-new-list'), findsNothing);
    expect(h.key('btn-pickup'), findsNothing);
    expect(h.key('btn-trash'), findsNothing);
    expect(h.key('btn-sort'), findsNothing);
    expect(h.key('list-all'), findsNothing);
    expect(h.key('chip:today'), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    // 快捷抽屉是窄屏专属：桌面用顶部输入框 + 详情面板。
    expect(h.key('add-task'), findsNothing);
  });
}
