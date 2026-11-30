import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/application/answer_bank_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_bank.dart';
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

class _Ai implements AiTransport {
  @override
  Future<AiHttpReply> send(AiHttpRequest request,
          {Duration timeout = const Duration(seconds: 60)}) async =>
      AiHttpReply(
        statusCode: 200,
        body: jsonEncode(<String, Object?>{
          'choices': <Object?>[
            <String, Object?>{
              'message': <String, Object?>{
                'content': '{"answer":"A","confidence":0.9}',
              },
            },
          ],
        }),
      );
}

class _Boom implements AiTransport {
  @override
  Future<AiHttpReply> send(AiHttpRequest request,
          {Duration timeout = const Duration(seconds: 60)}) async =>
      throw Exception('connect failed');
}

const AnswerBankProfile _bank = AnswerBankProfile(
  id: 'b1',
  name: '本地题库',
  url: 'http://127.0.0.1:3000/search',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('什么都没有配：不发请求，只给一句提示', () async {
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: AnswerProfilesModel(secure: InMemorySecureStore()),
      banks: AnswerBankModel(secure: InMemorySecureStore()),
      bridge: _Bridge(),
    );
    expect(setup.controller, isNull);
    expect(setup.message, contains('题库'));
  });

  test('只配题库且关了 AI 兜底：controller 可用但不带 AI 通道', () async {
    final AnswerBankModel banks = AnswerBankModel(secure: InMemorySecureStore());
    await banks.load();
    await banks.upsert(_bank);
    await banks.setAiFallback(false);

    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: AnswerProfilesModel(secure: InMemorySecureStore()),
      banks: banks,
      bridge: _Bridge(),
    );
    expect(setup.controller, isNotNull);
    expect(setup.controller!.client, isNull);
    expect(setup.controller!.bank, isNotNull);
    expect(setup.message, contains('仅题库'));
  });

  test('题库 + AI 兜底：两路都挂上', () async {
    final AnswerBankModel banks = AnswerBankModel(secure: InMemorySecureStore());
    await banks.load();
    await banks.upsert(_bank);

    final AnswerProfilesModel profiles =
        AnswerProfilesModel(secure: InMemorySecureStore());
    await profiles.load();
    await profiles.upsert(const AiProfile(
        id: 'p1', name: 'x', protocol: AiProtocol.openai, model: 'm'));
    await profiles.setKey('p1', 'k');

    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: profiles,
      banks: banks,
      bridge: _Bridge(),
      aiClient: AiAnswerClient(transport: _Ai()),
    );
    expect(setup.controller!.client, isNotNull);
    expect(setup.controller!.bank, isNotNull);
    expect(setup.controller!.apiKey, 'k');
  });

  test('题库请求失败：错误只报一次，随后照常回落 AI', () async {
    final AnswerBankModel banks = AnswerBankModel(secure: InMemorySecureStore());
    await banks.load();
    await banks.upsert(_bank);

    final AnswerProfilesModel profiles =
        AnswerProfilesModel(secure: InMemorySecureStore());
    await profiles.load();
    await profiles.upsert(const AiProfile(
        id: 'p1', name: 'x', protocol: AiProtocol.openai, model: 'm'));
    await profiles.setKey('p1', 'k');

    final List<String> errors = <String>[];
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: profiles,
      banks: banks,
      bridge: _Bridge(),
      aiClient: AiAnswerClient(transport: _Ai()),
      bankClient: AnswerBankClient(transport: _Boom()),
      onBankError: errors.add,
    );
    const QuestionSnapshot q = QuestionSnapshot(
      index: 1,
      qid: '101',
      type: AnswerQuestionType.single,
      stem: '太阳系中体积最大的行星是？',
      options: <AnswerOption>[
        AnswerOption(letter: 'A', text: '木星'),
        AnswerOption(letter: 'B', text: '土星'),
      ],
    );
    expect(await setup.controller!.bank!(q), isNull);
    expect(await setup.controller!.bank!(q), isNull);
    expect(errors, hasLength(1));
    expect(errors.single, contains('题库请求失败'));
  });
}
