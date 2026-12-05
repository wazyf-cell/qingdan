/// 截屏搜题的通道处理：用哪份配置、Key 从哪来、Kotlin 只发 base64 也行。
///
/// 这里不模拟平台消息，直接调 `ScreenQaChannel.handleAsk`——平台那一层只是把
/// 参数搬过来，真正的取舍（没有生效配置 / 没填 Key / 图片前缀）都在这个方法里。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/application/screen_qa_answerer.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/screen_qa/screen_qa_channel.dart';
import 'package:qingdan/features/settings/answer_profiles_model.dart';
import 'package:qingdan/sync/secure_store.dart';

class _EchoTransport implements AiTransport {
  AiHttpRequest? seen;

  @override
  Future<AiHttpReply> send(AiHttpRequest request, {Duration? timeout}) async {
    seen = request;
    return const AiHttpReply(
      statusCode: 200,
      body: '{"choices":[{"message":{"content":"答案：A\\n理由：x"}}]}',
    );
  }
}

AiProfile _profile({String baseUrl = 'https://api.example.com/v1'}) => AiProfile(
      id: 'p1',
      name: '测试配置',
      protocol: AiProtocol.openai,
      model: 'gpt-4o-mini',
      baseUrl: baseUrl,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AnswerProfilesModel profiles;
  late _EchoTransport transport;
  late ScreenQaAnswerer answerer;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    profiles = AnswerProfilesModel(secure: InMemorySecureStore());
    transport = _EchoTransport();
    answerer = ScreenQaAnswerer(client: AiAnswerClient(transport: transport));
  });

  Future<Map<String, Object?>> ask(String image) => ScreenQaChannel.handleAsk(
        profiles: profiles,
        answerer: answerer,
        imageDataUrl: image,
      );

  test('没有生效的 AI 配置：说明去哪加，不发请求', () async {
    final Map<String, Object?> r = await ask('data:image/jpeg;base64,QQ==');
    expect(r['text'], isNull);
    expect(r['error'], contains('生效的 AI 配置'));
    expect(transport.seen, isNull);
  });

  test('Kotlin 只发 base64 时补成 data URL，答案原样带回', () async {
    await profiles.upsert(_profile());
    await profiles.setKey('p1', 'sk-test');

    final Map<String, Object?> r = await ask('QUJD');

    expect(r['error'], isNull);
    expect(r['text'], '答案：A\n理由：x');
    final List<Object?> messages =
        transport.seen!.body['messages']! as List<Object?>;
    final Map<Object?, Object?> user = messages[1]! as Map<Object?, Object?>;
    final List<Object?> parts = user['content']! as List<Object?>;
    expect(
      (parts[1]! as Map<Object?, Object?>)['image_url'],
      containsPair('url', 'data:image/jpeg;base64,QUJD'),
    );
  });

  test('远端地址 + 空 Key：直接说清是 Key 的问题，不白跑一次 401', () async {
    await profiles.upsert(_profile());

    final Map<String, Object?> r = await ask('data:image/jpeg;base64,QQ==');

    expect(r['text'], isNull);
    expect(r['error'], contains('没填 Key'));
    expect(transport.seen, isNull);
  });

  test('本机地址可以不带 Key（与连通测试同一口径）', () async {
    await profiles.upsert(_profile(baseUrl: 'http://127.0.0.1:11434/v1'));

    final Map<String, Object?> r = await ask('data:image/jpeg;base64,QQ==');

    expect(r['error'], isNull);
    expect(r['text'], isNotNull);
  });

  test('没截图：回一句原因，不发请求', () async {
    await profiles.upsert(_profile());
    await profiles.setKey('p1', 'sk-test');

    final Map<String, Object?> r = await ask('  ');

    expect(r['error'], '没有拿到截图');
    expect(transport.seen, isNull);
  });
}
