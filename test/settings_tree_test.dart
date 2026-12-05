// 设置树的一级分组与进出（v1.0.19：五组一级 + 二级整页）。
//
// 一级首页钉两件事：顶部版本行、五个分组的 key/标题/副文案，且没有内联节内容。
// 每个分组点进去是整页（顶栏写组名），组页里再点节名才进节内容页。
// 各二级节页内内容在 `settings_sections_test.dart`，桌面对话框形态在
// `settings_dialog_test.dart`；共用夹具在 `settings_page_harness.dart`。

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/features/chaoxing/chaoxing_model.dart';
import 'package:qingdan/features/settings/about_section.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/features/settings/settings_model.dart';
import 'package:qingdan/features/settings/settings_nav.dart';
import 'package:qingdan/features/settings/settings_page.dart';
import 'package:qingdan/notify/notify_settings.dart';
import 'package:qingdan/sync/sync_config_store.dart';
import 'package:qingdan/theme/app_theme.dart';
import 'package:qingdan/theme/theme_mode_model.dart';

import 'settings_page_harness.dart';

void main() {
  late SettingsPageHarness h;
  late SettingsModel settings;

  setUp(() async {
    h = await SettingsPageHarness.open();
    settings = h.settings;
  });

  Future<void> pumpNarrow(WidgetTester tester, {double width = 411}) =>
      h.pumpNarrow(tester, width: width);

  testWidgets('设置首页：顶部版本行 + 恰好五个分组，且没有内联的节内容',
      (WidgetTester tester) async {
    await pumpNarrow(tester);

    // 版本行：版本 + 更新通道，点击进关于页。
    expect(find.byKey(const ValueKey<String>('settings-version')), findsOneWidget);
    expect(find.text('当前版本 v$kAppVersion · 更新通道 GitHub Releases'),
        findsOneWidget);

    for (final String key in groupKeys) {
      expect(find.byKey(ValueKey<String>(key)), findsOneWidget,
          reason: '一级缺分组 $key');
    }
    for (final String title in groupTitles) {
      expect(find.text(title), findsOneWidget,
          reason: '一级分组标题 $title 重复或缺');
    }
    // 内容在二级页里：一级不该同时出现「启用同步」这类控件。
    expect(find.text('启用同步'), findsNothing);
    expect(find.text('主题'), findsNothing);
    // 每行都得有一行副文案告诉用户这组里有什么（不许留空话行）。
    for (final String key in groupKeys) {
      final ListTile row =
          tester.widget<ListTile>(find.byKey(ValueKey<String>(key)));
      expect(row.subtitle, isNotNull, reason: '$key 缺副文案');
    }
  });

  testWidgets('五个分组逐个点开：顶栏标题正确、组页列出对应节、能退回来',
      (WidgetTester tester) async {
    await pumpNarrow(tester);
    for (final String key in groupKeys) {
      await h.openGroup(tester, key);
      final int index = groupKeys.indexOf(key);
      final AppBar bar =
          tester.widget<AppBar>(find.widgetWithIcon(AppBar, Icons.arrow_back).first);
      expect((bar.title as Text).data, groupTitles[index],
          reason: '$key 的分组页顶栏标题不对');
      // 组页至少有一行可点；通用组里应有「关于」这个二级页。
      expect(find.byType(ListTile), findsWidgets);
      if (key == 'settings-group-general') {
        expect(find.byKey(const ValueKey<String>('settings-about')),
            findsOneWidget);
      }
      await h.back(tester);
      expect(find.byKey(ValueKey<String>(key)), findsOneWidget,
          reason: '${groupTitles[index]} 退不回一级');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('版本行点开进关于页', (WidgetTester tester) async {
    await pumpNarrow(tester);
    await tester.tap(find.byKey(const ValueKey<String>('settings-version')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('app-version')), findsOneWidget);
    expect(find.text('v$kAppVersion'), findsOneWidget);
    await h.back(tester);
    expect(find.byKey(const ValueKey<String>('settings-version')), findsOneWidget);
  });

  testWidgets('通用组里的「关于」也是二级页（不单独占一级）',
      (WidgetTester tester) async {
    await pumpNarrow(tester);
    // 一级只有「通用」，没有单独的「关于」行。
    expect(find.text('关于'), findsNothing);
    await h.openGroup(tester, 'settings-group-general');
    await h.openRow(tester, 'settings-about');
    expect(find.byKey(const ValueKey<String>('app-version')), findsOneWidget);
    await h.back(tester);
    await h.back(tester);
    expect(find.byKey(const ValueKey<String>('settings-group-general')),
        findsOneWidget);
  });

  testWidgets('只有一个节的组：点一级行直进节内容页，不推空转的组页',
      (WidgetTester tester) async {
    // 真机上五组都有两个以上节，走不到这条分支；用注入的单节组钉住它，
    // 免得以后有人把这条捷径改回去（多跳一层只看到一行，等于白点一次）。
    await tester.pumpWidget(MultiProvider(
      providers: <SingleChildWidget>[
        ChangeNotifierProvider<SettingsModel>.value(value: h.settings),
        ChangeNotifierProvider<NotifySettingsStore>.value(value: h.notifySettings),
        ChangeNotifierProvider<ChaoxingModel>.value(value: h.cx.model),
        ChangeNotifierProvider<AnswerBankModel>.value(value: h.banks),
        ChangeNotifierProvider<ThemeModeModel>(
            create: (_) => ThemeModeModel(ThemeMode.system)),
        Provider<SyncConfigStore>(create: (_) => SyncConfigStore()),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SettingsPage(
            groups: <SettingsGroup>[
              SettingsGroup(
                id: SettingsGroupId.general,
                icon: Icons.tune,
                title: '只有一个节',
                subtitle: '测试用注入组',
                entries: <SettingsEntry>[
                  SettingsEntry(
                    id: SettingsSectionId.about,
                    icon: Icons.info_outline,
                    title: '关于',
                    subtitle: '版本与使用说明',
                    content: (bool showTitle) => AboutSection(showTitle: showTitle),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('settings-group-general')));
    await tester.pumpAndSettle();

    // 直接落在节内容页：关于页的版本行在，组页那行「关于」不在。
    expect(find.byKey(const ValueKey<String>('app-version')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('settings-about')), findsNothing,
        reason: '不该先推一层只有一行的组页');

    // 返回一次就回到一级，不是回到组页。
    await h.back(tester);
    expect(find.byKey(const ValueKey<String>('settings-group-general')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('trash.purgeDays 落盘往返：存 7 读回 7，非法值回退默认 30', () async {
    await settings.setTrashPurgeDays(7);
    final SharedPreferences p = await SharedPreferences.getInstance();
    expect(p.getInt(SettingsModel.kTrashPurgeDaysKey), 7);

    final SettingsModel reloaded = SettingsModel(prefs: p);
    await reloaded.load();
    expect(reloaded.trashPurgeDays, 7);

    await p.setInt(SettingsModel.kTrashPurgeDaysKey, 15);
    final SettingsModel bogus = SettingsModel(prefs: p);
    await bogus.load();
    expect(bogus.trashPurgeDays, SettingsModel.kTrashPurgeDaysDefault);
  });

  test('showAnswerEntry 默认开；存 false 读回 false', () async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    expect(p.getBool(SettingsModel.kShowAnswerEntryKey), isNull,
        reason: '没写过就是默认开，不该预写 true');

    await settings.setShowAnswerEntry(false);
    expect(p.getBool(SettingsModel.kShowAnswerEntryKey), isFalse);

    final SettingsModel reloaded = SettingsModel(prefs: p);
    await reloaded.load();
    expect(reloaded.showAnswerEntry, isFalse,
        reason: '读回设置不该变回默认开');

    await p.remove(SettingsModel.kShowAnswerEntryKey);
    final SettingsModel fresh = SettingsModel(prefs: p);
    await fresh.load();
    expect(fresh.showAnswerEntry, isTrue, reason: 'key 缺失时默认开');
  });

  test('kAppVersion 必须与 pubspec.yaml 的 version 同步', () {
    final String pubspec = File('pubspec.yaml').readAsStringSync();
    final RegExpMatch? m =
        RegExp(r'^version:\s*([0-9][\w.\-+]*)', multiLine: true)
            .firstMatch(pubspec);
    expect(m, isNotNull, reason: 'pubspec.yaml 里找不到 version: 行');
    expect(kAppVersion, m!.group(1)!.split('+').first,
        reason: '改了 pubspec 版本号要同步 about_section.dart 的 kAppVersion');
  });
}
