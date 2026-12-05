// v1.0.19 设置分组的交互与通知实测（待做清单第 5、6、7 条）。
//
// 覆盖：
//  - 学习通 → 账号与答题入口：「显示答题入口」默认开，点一下落盘 false；
//  - 通知与提醒页：三类提醒实测块都在，测试通知走假 sink，不发真插件；
//  - 权限被禁用时要点名是哪一层（应用权限 / 系统总开关）。
//
// 通知部分的夹具复用 `notify_section_harness.dart`；分组导航复用
// `settings_page_harness.dart`。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/features/settings/notify_test_rows.dart';
import 'package:qingdan/features/settings/settings_model.dart';
import 'package:qingdan/notify/notification_service.dart';

import 'notify_section_harness.dart';
import 'settings_page_harness.dart';

void main() {
  group('答题入口开关', () {
    late SettingsPageHarness h;

    setUp(() async {
      h = await SettingsPageHarness.open();
    });

    testWidgets('学习通组 → 账号与入口：默认开，关闭后落盘 chaoxing.showAnswerEntry',
        (WidgetTester tester) async {
      await h.pumpNarrow(tester);
      // 学习通组里有两个节（账号与入口 / 答题来源），所以还是「一级 → 组页 →
      // 节页」三层；组页不再是只有一行的空转层（2026-12-02 改）。
      await h.openGroup(tester, 'settings-group-chaoxing');
      expect(find.byKey(const ValueKey<String>('settings-answerSource')),
          findsOneWidget,
          reason: '组页必须同时列出两个节，否则这一层仍是空转');
      await h.openRow(tester, 'settings-chaoxing');

      final SwitchListTile sw = tester.widget<SwitchListTile>(
          find.byKey(const ValueKey<String>('cx-set-show-answer')));
      expect(sw.value, isTrue, reason: '默认必须开');

      await tester.tap(find.byKey(const ValueKey<String>('cx-set-show-answer')));
      await tester.pumpAndSettle();

      expect(h.settings.showAnswerEntry, isFalse);
      expect(h.prefs.getBool(SettingsModel.kShowAnswerEntryKey), isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  group('通知与提醒页', () {
    late NotifySectionHarness h;

    setUp(() async {
      h = await NotifySectionHarness.start();
    });

    tearDown(() => h.stop());

    testWidgets('三类提醒都能在设置里看到（作业 / 课表 / 小组件）',
        (WidgetTester tester) async {
      await h.pumpSection(tester);
      // 三类块本身就在页面上，路径是 设置 → 外观与提醒 → 通知与提醒。
      await tester.ensureVisible(find.byKey(const ValueKey<String>(kNotifyTestTaskKey)));
      expect(find.byKey(const ValueKey<String>(kNotifyTestTaskKey)), findsOneWidget);
      expect(find.byKey(const ValueKey<String>(kNotifyTestCourseKey)), findsOneWidget);
      expect(find.byKey(const ValueKey<String>(kNotifyTestWidgetKey)), findsOneWidget);
      // 按钮文案三处：作业、课表各一条测试通知，小组件是「立即刷新一次」。
      expect(find.text('发一条测试通知'), findsNWidgets(2));
      expect(find.text('立即刷新一次'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('点「发一条测试通知」：走 showNow，不清空已排提醒',
        (WidgetTester tester) async {
      final ShowSink sink = ShowSink();
      h.sink = sink;
      await h.pumpSection(tester);

      final Finder action =
          find.byKey(const ValueKey<String>('$kNotifyTestTaskKey-action'));
      await tester.ensureVisible(action);
      final TextButton button = tester.widget<TextButton>(action);
      expect(button.onPressed, isNotNull, reason: '假 sink 支持时按钮应可点');
      await tester.tap(action);
      await tester.pumpAndSettle();

      expect(sink.shown, hasLength(1));
      expect(sink.shown.single, contains('待办提醒（测试）'));
      expect(sink.shown.single, contains(kTaskChannelId));
      expect(sink.calls, isNot(contains('cancelAll')),
          reason: '测试通知不许走全量重排');
      final Text result = tester.widget<Text>(
          find.byKey(const ValueKey<String>('$kNotifyTestTaskKey-result')));
      // v1.0.20：不再靠「插件没抛异常」报已发送。这个 harness 没有原生诊断通道，
      // 所以只能确认「交出去了」——回执读不到时如实说读不到，不许写已发送。
      expect(result.data, isNot(contains('已发送')),
          reason: '读不到回执就不能说已发送');
      expect(result.data, contains('读不到通知栏回执'));
    });

    testWidgets('权限被系统禁用：原因要点名是哪一层', (WidgetTester tester) async {
      h.sink.permission = false;
      h.sink.enabled = false;
      await h.pumpSection(tester);

      final Text reason = tester.widget<Text>(
          find.byKey(const ValueKey<String>('notify-perm-reason')));
      expect(reason.data, contains('应用没有获得通知权限'));
      expect(reason.data, contains('系统通知总开关也关着'));
      expect(find.byKey(const ValueKey<String>('notify-perm-battery')),
          findsOneWidget);
    });

    testWidgets('只有系统总开关被关：原因指向系统/厂商拦截',
        (WidgetTester tester) async {
      h.sink.permission = true;
      h.sink.enabled = false;
      await h.pumpSection(tester);

      final Text reason = tester.widget<Text>(
          find.byKey(const ValueKey<String>('notify-perm-reason')));
      expect(reason.data, contains('系统通知总开关被关闭'));
      expect(reason.data, isNot(contains('没有获得通知权限')));
    });
  });
}
