import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/settings/answer_profiles_model.dart';
import 'package:qingdan/sync/secure_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('保存配置：落 prefs，Key 落凭据库而非 prefs', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final InMemorySecureStore secure = InMemorySecureStore();
    final AnswerProfilesModel model = AnswerProfilesModel(secure: secure);
    await model.load();

    await model.upsert(const AiProfile(
      id: 'p1',
      name: 'DeepSeek',
      protocol: AiProtocol.openai,
      model: 'deepseek-chat',
    ));
    await model.setKey('p1', 'sk-secret');

    expect(secure.entries['answer.ai.p1.key'], 'sk-secret');
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AnswerProfilesModel.kProfilesKey), contains('DeepSeek'));
    // Key 不得出现在 prefs 的任何值里。
    for (final String k in prefs.getKeys()) {
      expect('${prefs.get(k)}', isNot(contains('sk-secret')));
    }
    expect(model.active?.id, 'p1');
  });

  test('重启后从 prefs 恢复配置与生效项', () async {
    final InMemorySecureStore secure = InMemorySecureStore();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerProfilesModel first = AnswerProfilesModel(secure: secure);
    await first.load();
    await first.upsert(const AiProfile(
      id: 'p1',
      name: 'A',
      protocol: AiProtocol.gemini,
      model: 'gemini-x',
    ));
    await first.upsert(const AiProfile(
      id: 'p2',
      name: 'B',
      protocol: AiProtocol.anthropic,
      model: 'claude-x',
    ));
    await first.setActive('p2');

    final AnswerProfilesModel second = AnswerProfilesModel(secure: secure);
    await second.load();
    expect(second.profiles.length, 2);
    expect(second.active?.id, 'p2');
    expect(second.active?.protocol, AiProtocol.anthropic);
  });

  test('删除配置：连 Key 一起删，生效项顺延', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final InMemorySecureStore secure = InMemorySecureStore();
    final AnswerProfilesModel model = AnswerProfilesModel(secure: secure);
    await model.load();
    await model.upsert(const AiProfile(
        id: 'p1', name: 'A', protocol: AiProtocol.openai, model: 'm'));
    await model.upsert(const AiProfile(
        id: 'p2', name: 'B', protocol: AiProtocol.openai, model: 'm'));
    await model.setKey('p1', 'k1');
    await model.remove('p1');
    expect(model.profiles.length, 1);
    expect(secure.entries.containsKey('answer.ai.p1.key'), isFalse);
    expect(model.active?.id, 'p2');
  });

  test('空 Key 等于删除；hasKey 反映真实状态', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final InMemorySecureStore secure = InMemorySecureStore();
    final AnswerProfilesModel model = AnswerProfilesModel(secure: secure);
    await model.load();
    await model.setKey('p1', 'abc');
    expect(await model.keyOf('p1'), 'abc');
    expect(await model.hasKey('p1'), isTrue);
    await model.setKey('p1', '   ');
    expect(await model.hasKey('p1'), isFalse);
  });

  test('手改坏的 prefs 按空表处理，不抛', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      AnswerProfilesModel.kProfilesKey: 'not-json',
    });
    final AnswerProfilesModel model =
        AnswerProfilesModel(secure: InMemorySecureStore());
    await model.load();
    expect(model.profiles, isEmpty);
    expect(model.active, isNull);
  });
}
