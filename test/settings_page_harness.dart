// 设置树测试的共用夹具（自 `settings_page_test.dart` 拆出；非 `_test` 文件，
// flutter test 不直接执行）。
//
// 拆分后的文件（v1.0.19 改成五组一级 + 二级整页）：
//  - `settings_tree_test.dart` —— 首页版本行 + 五个分组的顺序/副文案与进出
//    （外加 `trash.purgeDays` / `showAnswerEntry` 落盘往返、`kAppVersion` 对账）
//  - `settings_sections_test.dart` —— 外观 / 数据与同步 / 通用 / 关于四节的页内内容
//  - `settings_dialog_test.dart` —— 桌面对话框形态（扁平节列表 + 640×440 尺寸）
//  - `settings_groups_v1019_test.dart` —— 答题入口开关与通知实测（v1.0.19）
//
// 组与节的定义只有 `settings_nav.dart` 一份，所以这几份文件同时钉住**手机与桌面的一致**。
// 双端各 pump 一次（总纲铁律 8）。夹具不碰数据库。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/features/chaoxing/chaoxing_model.dart';
import 'package:qingdan/features/pickup/pickup_model.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/features/settings/answer_profiles_model.dart';
import 'package:qingdan/features/settings/settings_model.dart';
import 'package:qingdan/features/settings/settings_page.dart';
import 'package:qingdan/import/chaoxing/chaoxing_models.dart';
import 'package:qingdan/notify/notify_settings.dart';
import 'package:qingdan/sync/secure_store.dart';
import 'package:qingdan/sync/sync_config_store.dart';
import 'package:qingdan/theme/app_theme.dart';
import 'package:qingdan/theme/theme_mode_model.dart';

import 'chaoxing_harness.dart';

/// 五组一级（v1.0.19，待做清单第 5 条）。
const List<String> groupKeys = <String>[
  'settings-group-general',
  'settings-group-appearanceNotify',
  'settings-group-dataSync',
  'settings-group-chaoxing',
  'settings-group-aiAndBank',
];
const List<String> groupTitles = <String>[
  '通用',
  '外观与提醒',
  '数据与同步',
  '学习通',
  'AI 与题库',
];

/// 二级节（桌面对话框是扁平列表，顺序跟随五组）。
const List<String> sectionKeys = <String>[
  'settings-general',
  'settings-pickup',
  'settings-about',
  'settings-appearance',
  'settings-notify',
  'settings-data',
  'settings-course',
  'settings-chaoxing',
  'settings-answerSource',
  'settings-aiAnswer',
  'settings-answerBank',
];
const List<String> sectionTitles = <String>[
  '通用设置',
  '取件码',
  '关于',
  '外观',
  '通知与提醒',
  '同步与回收站',
  '课表与导出',
  '账号与入口',
  '答题来源',
  'AI 答题',
  '题库答题',
];

Future<T?> io<T>(WidgetTester tester, Future<T?> Function() body) =>
    tester.runAsync<T?>(body);

class SettingsPageHarness {
  SettingsPageHarness();

  late SettingsModel settings;
  late NotifySettingsStore notifySettings;
  late SharedPreferences prefs;
  late ChaoxingHarness cx;

  /// 「学习通 → 答题来源」节要读题库配置；真机由 `buildAnswerProviders`
  /// 在 MaterialApp 之上挂好，这里用同一份模型补上，避免测试里多一层缺 Provider。
  late AnswerBankModel banks;

  /// 「AI 与题库 → 截屏搜题」节要读 AI 配置（当前生效的是哪份）。
  late AnswerProfilesModel profiles;

  /// 「通用 → 取件码」节要读打开方式与自建站点。
  late PickupModel pickup;

  /// 原 `setUp` 的 body，顺序一字未动。
  static Future<SettingsPageHarness> open() async {
    final SettingsPageHarness h = SettingsPageHarness();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    h.cx = ChaoxingHarness();
    await h.cx.start(tasks: <ChaoxingTask>[], loggedIn: false, seeded: false);
    h.cx.stubSeams();
    addTearDown(h.cx.restoreSeams);
    // harness 内部也会 setMockInitialValues（学习通 prefs 有自己的种子），
    // 所以**必须在其之后再取一次**：先取到的那份会被重置掉，
    // 之后「写进去再读回来」的断言就全成了 null。
    h.prefs = await SharedPreferences.getInstance();
    h.settings = SettingsModel(prefs: h.prefs);
    h.notifySettings = NotifySettingsStore(prefs: h.prefs);
    h.banks = AnswerBankModel(secure: InMemorySecureStore());
    await h.banks.load();
    h.profiles = AnswerProfilesModel(secure: InMemorySecureStore());
    await h.profiles.load();
    h.pickup = PickupModel(prefs: h.prefs);
    await h.pickup.load();
    return h;
  }

  Future<void> pumpNarrow(WidgetTester tester, {double width = 411}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: <SingleChildWidget>[
        ChangeNotifierProvider<SettingsModel>.value(value: settings),
        ChangeNotifierProvider<NotifySettingsStore>.value(value: notifySettings),
        ChangeNotifierProvider<ChaoxingModel>.value(value: cx.model),
        ChangeNotifierProvider<AnswerBankModel>.value(value: banks),
        ChangeNotifierProvider<AnswerProfilesModel>.value(value: profiles),
        ChangeNotifierProvider<PickupModel>.value(value: pickup),
        ChangeNotifierProvider<ThemeModeModel>(
            create: (_) => ThemeModeModel(ThemeMode.system)),
        Provider<SyncConfigStore>(create: (_) => SyncConfigStore()),
      ],
      // 主题必须走 AppTheme：`AppColors.of(context)` 读的是它装的扩展，
      // 裸 MaterialApp 会让每个自绘 widget 在 `!` 上炸。
      child: Consumer<ThemeModeModel>(
        builder: (BuildContext _, ThemeModeModel theme, _) => MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: theme.mode,
          home: const Scaffold(body: SettingsPage()),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// 从设置首页点进一个分组页（一级 → 二级）。
  Future<void> openGroup(WidgetTester tester, String groupKey) async {
    await tester.tap(find.byKey(ValueKey<String>(groupKey)));
    await tester.pumpAndSettle();
  }

  Future<void> openRow(WidgetTester tester, String rowKey) async {
    await tester.tap(find.byKey(ValueKey<String>(rowKey)));
    await tester.pumpAndSettle();
    // 「数据与同步」里的 SyncSection 在 initState 里读配置（SharedPreferences
    // 走真异步）。runAsync 之外假时钟不会替它把 Future 跑完，页面会一直停在
    // 「读取中…」——所以开完页给一次真实延时，再回假时钟推帧。
    await io(tester, () => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.pageBack();
    await tester.pumpAndSettle();
  }
}
