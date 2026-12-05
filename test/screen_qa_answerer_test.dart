/// 截屏搜题的一次问答：截图必须真的作为图片送出去，回复要清成可抄的句子。
///
/// 这里不碰通道，只钉「请求长什么样、回复怎么收拾、失败怎么说话」三件事；
/// 通道那层的取舍在 `screen_qa_channel_test.dart`。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/application/screen_qa_answerer.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_models.dart';

class _CaptureTransport implements AiTransport {
  _CaptureTransport(this.reply);

  final AiHttpReply reply;
  AiHttpRequest? seen;

  @override
  Future<AiHttpReply> send(AiHttpRequest request, {Duration? timeout}) async {
    seen = request;
    return reply;
  }
}

const AiProfile _profile = AiProfile(
  id: 'p1',
  name: '测试',
  protocol: AiProtocol.openai,
  model: 'gpt-4o-mini',
  baseUrl: 'https://api.example.com/v1',
);

String _openAiBody(String content) =>
    '{"choices":[{"message":{"content":${_json(content)}}}],'
    '"usage":{"prompt_tokens":120,"completion_tokens":40}}';

String _json(String s) => '"${s.replaceAll('"', r'\"').replaceAll('\n', r'\n')}"';

void main() {
  test('截图以 data URL 发给模型，回复清掉 Markdown', () async {
    final _CaptureTransport t =
        _CaptureTransport(AiHttpReply(statusCode: 200, body: _openAiBody('**答案：B**\n理由：x')));
    final ScreenQaAnswerer answerer =
        ScreenQaAnswerer(client: AiAnswerClient(transport: t));

    final ScreenQaReply r = await answerer.answer(
      profile: _profile,
      apiKey: 'sk-test',
      imageDataUrl: 'data:image/jpeg;base64,QUJD',
    );

    expect(r.error, isNull);
    expect(r.text, '答案：B\n理由：x');

    final Map<String, Object?> body = t.seen!.body;
    expect(body['model'], 'gpt-4o-mini');
    final List<Object?> messages = body['messages']! as List<Object?>;
    final Map<Object?, Object?> user = messages[1]! as Map<Object?, Object?>;
    final List<Object?> content = user['content']! as List<Object?>;
    final Map<Object?, Object?> imagePart = content[1]! as Map<Object?, Object?>;
    expect(imagePart['type'], 'image_url');
    expect(
      (imagePart['image_url']! as Map<Object?, Object?>)['url'],
      'data:image/jpeg;base64,QUJD',
    );
    expect(t.seen!.headers['Authorization'], 'Bearer sk-test');
  });

  test('没给截图就不发请求，直接回一句原因', () async {
    final _CaptureTransport t =
        _CaptureTransport(AiHttpReply(statusCode: 200, body: _openAiBody('不该到这')));
    final ScreenQaAnswerer answerer =
        ScreenQaAnswerer(client: AiAnswerClient(transport: t));

    final ScreenQaReply r = await answerer.answer(
      profile: _profile,
      apiKey: 'sk-test',
      imageDataUrl: '   ',
    );

    expect(r.text, isNull);
    expect(r.error, '没有拿到截图');
    expect(t.seen, isNull);
  });

  test('服务端报错折成一句可显示的话，不抛到通道外', () async {
    final _CaptureTransport t =
        _CaptureTransport(const AiHttpReply(statusCode: 401, body: '{"error":"bad key"}'));
    final ScreenQaAnswerer answerer = ScreenQaAnswerer(
      client: AiAnswerClient(transport: t, sleep: (Duration _) async {}),
    );

    final ScreenQaReply r = await answerer.answer(
      profile: _profile,
      apiKey: '',
      imageDataUrl: 'data:image/jpeg;base64,QUJD',
    );

    expect(r.text, isNull);
    expect(r.error, contains('401'));
  });

  test('模型回空内容时说「返回为空」，不显示一片空白', () async {
    final _CaptureTransport t = _CaptureTransport(
      const AiHttpReply(statusCode: 200, body: '{"choices":[{"message":{"content":""}}]}'),
    );
    final ScreenQaAnswerer answerer = ScreenQaAnswerer(
      client: AiAnswerClient(transport: t, sleep: (Duration _) async {}),
    );

    final ScreenQaReply r = await answerer.answer(
      profile: _profile,
      apiKey: 'k',
      imageDataUrl: 'data:image/jpeg;base64,QUJD',
    );

    expect(r.text, isNull);
    expect(r.error, isNotNull);
    expect(r.error, contains('响应结构异常'));
  });
}
