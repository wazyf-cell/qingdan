import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_session.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/features/settings/answer_profiles_model.dart';
import 'package:qingdan/sync/secure_store.dart';

/// 空 Key 的两条边界：本机网关照常作答，公网地址拦下并点名。
/// 真机验收时踩到的就是前者——「测试连通」能通、答题却报没配 AI。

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

const AnswerBankProfile _bank = AnswerBankProfile(
  id: 'b1',
  name: '本地题库',
  url: 'http://127.0.0.1:3000/search',
);

Future<AnswerBankModel> _banks() async {
  final AnswerBankModel banks = AnswerBankModel(secure: InMemorySecureStore());
  await banks.load();
  await banks.upsert(_bank);
  return banks;
}

Future<AnswerProfilesModel> _profiles(String name, String baseUrl) async {
  final AnswerProfilesModel profiles =
      AnswerProfilesModel(secure: InMemorySecureStore());
  await profiles.load();
  await profiles.upsert(AiProfile(
    id: 'p-$name',
    name: name,
    protocol: AiProtocol.openai,
    model: 'm',
    baseUrl: baseUrl,
  ));
  return profiles;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('本机网关没填 Key：照样挂 AI 通道（与连通测试结论一致）', () async {
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: await _profiles('本地网关', 'http://127.0.0.1:3425/v1'),
      banks: await _banks(),
      bridge: _Bridge(),
      aiClient: AiAnswerClient(transport: _Ai()),
    );
    expect(setup.controller!.client, isNotNull);
    expect(setup.controller!.apiKey, '');
    expect(setup.message, contains('交给 AI'));
  });

  test('公网地址没填 Key：不挂 AI，提示点名是哪份没填', () async {
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: await _profiles('某云', 'https://api.deepseek.com/v1'),
      banks: await _banks(),
      bridge: _Bridge(),
      aiClient: AiAnswerClient(transport: _Ai()),
    );
    expect(setup.controller!.client, isNull);
    expect(setup.message, contains('某云'));
    expect(setup.message, contains('没填 Key'));
  });
}
