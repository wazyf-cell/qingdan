/// 三模式在装配层的行为：选哪档就只挂哪条通道，缺配只降级、不换档。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_mode.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_session.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/features/settings/answer_profiles_model.dart';
import 'package:qingdan/sync/secure_store.dart';

class _Bridge implements AnswerPageBridge {
  @override
  Future<String?> extract() async => '[]';
  @override
  Future<String?> fillOne(Map<String, Object?> payload) async => '{"ok":true}';
  @override
  Future<String?> clearOne(String qid) async => '{"ok":true}';
  @override
  Future<void> reveal(String qid, {String scope = ''}) async {}
}

const AnswerBankProfile _bank = AnswerBankProfile(
  id: 'b1',
  name: '本地题库',
  url: 'http://127.0.0.1:3000/search',
);

Future<AnswerBankModel> _banks({
  bool withBank = true,
  AnswerMode mode = AnswerMode.bankThenAi,
}) async {
  final AnswerBankModel banks = AnswerBankModel(secure: InMemorySecureStore());
  await banks.load();
  if (withBank) await banks.upsert(_bank);
  await banks.setMode(mode);
  return banks;
}

Future<AnswerProfilesModel> _profiles({bool withAi = true}) async {
  final AnswerProfilesModel profiles =
      AnswerProfilesModel(secure: InMemorySecureStore());
  await profiles.load();
  if (withAi) {
    await profiles.upsert(const AiProfile(
      id: 'p1',
      name: '本地网关',
      protocol: AiProtocol.openai,
      model: 'm',
      baseUrl: 'http://127.0.0.1:3425/v1',
    ));
  }
  return profiles;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('仅 AI：配了题库也一份都不查', () async {
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: await _profiles(),
      banks: await _banks(mode: AnswerMode.aiOnly),
      bridge: _Bridge(),
    );
    expect(setup.controller, isNotNull);
    expect(setup.controller!.bank, isNull, reason: '模式选了仅 AI，题库不该上场');
    expect(setup.controller!.client, isNotNull);
    expect(setup.message, contains('仅 AI'));
  });

  test('仅题库：没配题库直接拦下，不偷偷走 AI', () async {
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: await _profiles(),
      banks: await _banks(withBank: false, mode: AnswerMode.bankOnly),
      bridge: _Bridge(),
    );
    expect(setup.controller, isNull);
    expect(setup.message, contains('仅题库'));
    expect(setup.message, contains('还没有启用的题库'));
  });

  test('题库 + AI 但 AI 没配：降级成仅题库，不换档也不报错', () async {
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: await _profiles(withAi: false),
      banks: await _banks(),
      bridge: _Bridge(),
    );
    expect(setup.controller, isNotNull);
    expect(setup.controller!.bank, isNotNull);
    expect(setup.controller!.client, isNull);
    expect(setup.message, contains('仅题库'));
  });

  test('仅 AI 但 AI 没配且没有题库：一句提示，不发请求', () async {
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: await _profiles(withAi: false),
      banks: await _banks(withBank: false, mode: AnswerMode.aiOnly),
      bridge: _Bridge(),
    );
    expect(setup.controller, isNull);
    expect(setup.message, contains('仅 AI'));
  });
}
