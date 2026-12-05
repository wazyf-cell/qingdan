/// 设置 · 截屏搜题：平台边界与「当前用哪份配置」这两件必须写在界面上。
///
/// `debugDefaultTargetPlatformOverride` 必须在**测试体内**改回 null：
/// flutter_test 在跑完 body 后立刻校验 foundation 的调试变量，
/// 放在 tearDown 里已经太晚（会报「was changed by the test」）。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/settings/answer_profiles_model.dart';
import 'package:qingdan/features/settings/screen_qa_section.dart';
import 'package:qingdan/features/settings/settings_nav.dart';
import 'package:qingdan/sync/secure_store.dart';
import 'package:qingdan/theme/app_theme.dart';

Future<AnswerProfilesModel> _emptyProfiles() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final AnswerProfilesModel m =
      AnswerProfilesModel(secure: InMemorySecureStore());
  await m.load();
  return m;
}

Future<void> _pump(WidgetTester tester, AnswerProfilesModel profiles) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<AnswerProfilesModel>.value(
      value: profiles,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: ScreenQaSection()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('设置树里挂着「截屏搜题」：入口不能只在代码里存在', () {
    final SettingsEntry entry = settingsEntries()
        .firstWhere((SettingsEntry e) => e.id == SettingsSectionId.screenQa);
    expect(entry.title, '截屏搜题');
    expect(entry.rowKey, 'settings-screenQa');
  });

  // widget 测试的默认平台就是 Android，第一条不用改。
  testWidgets('Android：说明它不点不填，并给出启动按钮', (WidgetTester tester) async {
    await _pump(tester, await _emptyProfiles());

    expect(find.byKey(const ValueKey<String>('screen-qa-intro')), findsOneWidget);
    expect(find.text('启动悬浮球'), findsOneWidget);
    // 没有配置时要说清点了也没用，而不是等用户点了再弹错。
    expect(find.byKey(const ValueKey<String>('screen-qa-profile')), findsOneWidget);
    expect(find.textContaining('当前没有生效的 AI 配置'), findsOneWidget);
  });

  testWidgets('Windows：明确说这一项只在 Android 上有，不显示假按钮',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await _pump(tester, await _emptyProfiles());

      expect(find.byKey(const ValueKey<String>('screen-qa-unsupported')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('screen-qa-toggle')), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('有生效配置时显示配置名（截图会发到那家服务商）',
      (WidgetTester tester) async {
    final AnswerProfilesModel profiles = await _emptyProfiles();
    await profiles.upsert(const AiProfile(
      id: 'p1',
      name: '本地网关',
      protocol: AiProtocol.openai,
      model: 'gpt-4o-mini',
      baseUrl: 'http://127.0.0.1:11434/v1',
    ));

    await _pump(tester, profiles);

    expect(find.textContaining('本地网关'), findsOneWidget);
  });
}
