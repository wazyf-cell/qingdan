// 「自动更新课表」的两个界面件：设置页开关（默认关）与课表页更新提示条。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/features/course/course_auto_fetch_tile.dart';
import 'package:qingdan/features/course/course_update_banner.dart';
import 'package:qingdan/import/jiaowu/jiaowu_session.dart';
import 'package:qingdan/theme/app_theme.dart';

Widget _host(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('开关默认关，文案说明「需先登录一次」', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpWidget(_host(const CourseAutoFetchTile()));
    await tester.pumpAndSettle();

    final SwitchListTile tile = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey<String>('setup-auto-fetch')));
    expect(tile.value, isFalse, reason: '默认必须是关的');
    expect(find.textContaining('需先在「从教务系统抓取」里登录一次'), findsOneWidget);
  });

  testWidgets('打开开关写进 prefs，再进来还是开', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpWidget(_host(const CourseAutoFetchTile()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('setup-auto-fetch')));
    await tester.pumpAndSettle();

    final SharedPreferences p = await SharedPreferences.getInstance();
    expect(p.getBool(kAutoFetchEnabledKey), isTrue);
    expect(find.textContaining('已打开，还没拉取过'), findsOneWidget);
  });

  testWidgets('已经开着时进来就是开，并显示上次拉取时间', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      kAutoFetchEnabledKey: true,
      kJiaowuLastFetchAtKey:
          DateTime(2026, 12, 8, 9, 5).millisecondsSinceEpoch,
    });
    await tester.pumpWidget(_host(const CourseAutoFetchTile()));
    await tester.pumpAndSettle();

    final SwitchListTile tile = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey<String>('setup-auto-fetch')));
    expect(tile.value, isTrue);
    expect(find.textContaining('上次拉取 12-8 09:05'), findsOneWidget);
  });

  testWidgets('更新提示条：导入与「这次先不看」各自回调', (tester) async {
    var imported = 0;
    var dismissed = 0;
    await tester.pumpWidget(_host(CourseUpdateBanner(
      onImport: () => imported++,
      onDismiss: () => dismissed++,
    )));

    expect(find.text('教务课表有更新'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('course-update-import')));
    await tester.tap(find.byKey(const ValueKey<String>('course-update-dismiss')));
    expect(imported, 1);
    expect(dismissed, 1);
  });
}
