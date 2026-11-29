/// M7.1 答题页的真机隔离夹具入口（不随正式包发布）。
///
/// 目的：在不碰学习通原账号、不碰真实作业的前提下，用本地静态页复现学习通
/// 整卷预览的 DOM 契约（`sigleQuestionDiv_<qid>` / `typeName<qid>` /
/// `num_option[data]` / `submitAjaxHandle` 单把手），把答题页的
/// 提取 → AI 请求 → 串行填写 → 落库 → 刷新保持整条链路跑在真 WebView 里。
///
/// 构建：
///   python -m http.server 18080 --bind 127.0.0.1 --directory tool/fixture
///   adb reverse tcp:18080 tcp:18080
///   adb reverse tcp:3425 tcp:3425        # 本机模型网关
///   flutter build apk --release -t tool/m71_fixture_main.dart \
///       --target-platform android-arm64
///   adb install -r build/app/outputs/flutter-apk/app-release.apk
///
/// 夹具用内存 prefs 与内存凭据库，**不会写到设备上的正式配置**。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_page.dart';
import 'package:qingdan/features/settings/answer_profiles_model.dart';
import 'package:qingdan/import/chaoxing/chaoxing_models.dart';
import 'package:qingdan/sync/secure_store.dart';
import 'package:qingdan/theme/app_theme.dart';

/// 夹具页面地址：经 adb reverse 指向本机 `python -m http.server`。
const String kFixtureUrl = 'http://127.0.0.1:18080/m71_fixture.html';

/// 夹具用的 AI 配置：走本机 magpie 网关（OpenAI 兼容），真机可用 adb reverse。
const AiProfile kFixtureProfile = AiProfile(
  id: 'fixture',
  name: 'M7 真机夹具',
  protocol: AiProtocol.openai,
  baseUrl: 'http://127.0.0.1:3425/v1',
  model: 'group/smart-split',
);

const ChaoxingTask kFixtureTask = ChaoxingTask(
  id: 'fixture',
  courseId: '0',
  courseName: '夹具',
  title: 'M7 隔离试卷',
  kind: '作业',
  ongoing: true,
  detailEntryUrl: kFixtureUrl,
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 内存 prefs + 内存凭据库：不读写设备上的正式配置与 Key。
  // 夹具本身就是测试壳，这里用测试专用入口是刻意选择。
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final SecureStore secure =
      InMemorySecureStore(<String, String>{'answer.ai.fixture.key': 'fixture'});
  final AnswerProfilesModel profiles = AnswerProfilesModel(secure: secure);
  await profiles.load();
  await profiles.upsert(kFixtureProfile);
  await profiles.setActive(kFixtureProfile.id);

  runApp(
    ChangeNotifierProvider<AnswerProfilesModel>.value(
      value: profiles,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: const ChaoxingAnswerPage(task: kFixtureTask),
      ),
    ),
  );
}
