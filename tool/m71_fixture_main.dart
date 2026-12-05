/// M7.1 答题页的真机隔离夹具入口（不随正式包发布）。
///
/// 目的：在不碰学习通原账号、不碰真实作业的前提下，用本地静态页复现学习通
/// 整卷预览的 DOM 契约（`sigleQuestionDiv_<qid>` / `typeName<qid>` /
/// `num_option[data]` / `submitAjaxHandle` 单把手），把答题页的
/// 提取 → AI 请求 → 串行填写 → 落库 → 刷新保持整条链路跑在真 WebView 里。
///
/// 构建：
///   python tool/fixture/paper_server.py            # 18080：整卷 + 单题页
///   python tool/fixture/ai_server.py 3437          # 假模型，答案固定
///   adb reverse tcp:18080 tcp:18080
///   adb reverse tcp:3437 tcp:3437
///   flutter build apk --release -t tool/m71_fixture_main.dart \
///       --target-platform android-arm64 --no-pub
///   adb install -r build/app/outputs/flutter-apk/app-release.apk
///
/// 夹具用内存 prefs 与内存凭据库，**不会写到设备上的正式配置**。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_page.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/features/settings/answer_profiles_model.dart';
import 'package:qingdan/import/chaoxing/chaoxing_models.dart';
import 'package:qingdan/sync/secure_store.dart';
import 'package:qingdan/theme/app_theme.dart';

/// 夹具页面地址：经 adb reverse 指向本机 `paper_server.py`。
///
/// 默认打开 `/full.html`（整卷 7 题，第 6 题是含两小问的复合题）；构建时加
/// `--dart-define=redo=1` 换成 `?redo=1` 的「未达到及格线，请重做」态，
/// 用来压「页面里点重做 → 不重载也要解锁 → 再点开始答题能跑」这条。
/// 注意用 `String.fromEnvironment`：`bool.fromEnvironment` 只认 `true/false`，
/// 传 `1` 会被当成 false（踩过一次）。
/// `--dart-define=single=1` 改成手机版**单题页**（`/m71_fixture.html` 302 到
/// `/mooc-ans/work/phone/doHomeWork`），用来压整卷预取那条链路——只有单题页 URL
/// 才会走 `runPrefetchSession`（读并行 + 写串行）。
const String kFixtureUrl = String.fromEnvironment('redo') == '1'
    ? 'http://127.0.0.1:18080/full.html?redo=1'
    : String.fromEnvironment('single') == '1'
        ? 'http://127.0.0.1:18080/m71_fixture.html'
        : 'http://127.0.0.1:18080/full.html';

/// 夹具用的 AI 配置：走本机假模型（`tool/fixture/ai_server.py 3437`），
/// 答案按题干关键词固定，不受真实网关波动影响。
const AiProfile kFixtureProfile = AiProfile(
  id: 'fixture',
  name: 'M7 真机夹具',
  protocol: AiProtocol.openai,
  baseUrl: 'http://127.0.0.1:3437/v1',
  model: 'fake-model',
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
  // 题库模型必须一起给：答题页会 read 它，缺了就 ProviderNotFound。
  // 两个夹具题库：`bankfix` 按标准契约命中（`tool/fixture/bank_server.py 18081`），
  // `bankdead` 是没人监听的地址（18082）——验「报错只报一次、命中即停、
  // 全空落 AI」这三条。
  final AnswerBankModel banks = AnswerBankModel(secure: secure);
  await banks.load();
  await banks.upsert(const AnswerBankProfile(
    id: 'bankfix',
    name: '夹具题库',
    url: 'http://127.0.0.1:18081/search',
  ));
  await banks.upsert(const AnswerBankProfile(
    id: 'bankdead',
    name: '夹具题库（死地址）',
    url: 'http://127.0.0.1:18082/search',
    order: 1,
  ));

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AnswerProfilesModel>.value(value: profiles),
        ChangeNotifierProvider<AnswerBankModel>.value(value: banks),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: const ChaoxingAnswerPage(task: kFixtureTask),
      ),
    ),
  );
}
