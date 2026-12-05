import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/ai_models_api.dart';
import 'package:qingdan/domain/answer_models.dart';

const AiProfile _openai = AiProfile(
  id: 'a',
  name: 'o',
  protocol: AiProtocol.openai,
  model: 'gpt-x',
);
const AiProfile _anthropic = AiProfile(
  id: 'b',
  name: 'a',
  protocol: AiProtocol.anthropic,
  model: 'claude-x',
);
const AiProfile _gemini = AiProfile(
  id: 'c',
  name: 'g',
  protocol: AiProtocol.gemini,
  model: 'gemini-x',
);

void main() {
  test('OpenAI 请求体：无图时 content 是纯文本，默认地址正确', () {
    final AiHttpRequest r = buildChatRequest(const AiChatRequest(
      profile: _openai,
      system: 'sys',
      userText: 'q',
      apiKey: 'k1',
      jsonMode: true,
    ));
    expect(r.url.toString(), 'https://api.openai.com/v1/chat/completions');
    expect(r.headers['Authorization'], 'Bearer k1');
    final List<dynamic> messages = r.body['messages'] as List<dynamic>;
    expect((messages.last as Map)['content'], 'q');
    expect(r.body['response_format'], isNotNull);
  });

  test('OpenAI 带图：content 变成 parts 数组', () {
    final AiHttpRequest r = buildChatRequest(const AiChatRequest(
      profile: _openai,
      system: 's',
      userText: 'q',
      imageDataUrls: <String>['data:image/png;base64,AAA'],
      apiKey: 'k',
    ));
    final List<dynamic> messages = r.body['messages'] as List<dynamic>;
    final List<dynamic> content = (messages.last as Map)['content'] as List<dynamic>;
    expect(content.length, 2);
    expect((content.last as Map)['type'], 'image_url');
  });

  test('Anthropic：图片 source 用 media_type + base64', () {
    final AiHttpRequest r = buildChatRequest(const AiChatRequest(
      profile: _anthropic,
      system: 's',
      userText: 'q',
      imageDataUrls: <String>['data:image/jpeg;base64,BBB'],
      apiKey: 'k',
    ));
    expect(r.url.toString(), 'https://api.anthropic.com/v1/messages');
    expect(r.headers['x-api-key'], 'k');
    final List<dynamic> messages = r.body['messages'] as List<dynamic>;
    final List<dynamic> content = (messages.first as Map)['content'] as List<dynamic>;
    final Map<String, dynamic> src =
        (content.last as Map)['source'] as Map<String, dynamic>;
    expect(src['media_type'], 'image/jpeg');
    expect(src['data'], 'BBB');
  });

  test('Gemini：inline_data 用 mime_type，带图走 parts', () {
    final AiHttpRequest r = buildChatRequest(const AiChatRequest(
      profile: _gemini,
      system: 's',
      userText: 'q',
      imageDataUrls: <String>['data:image/png;base64,CCC'],
      apiKey: 'k',
    ));
    expect(r.url.toString(),
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-x:generateContent');
    final List<dynamic> contents = r.body['contents'] as List<dynamic>;
    final List<dynamic> parts = (contents.first as Map)['parts'] as List<dynamic>;
    final Map<String, dynamic> inline =
        (parts.last as Map)['inline_data'] as Map<String, dynamic>;
    expect(inline['mime_type'], 'image/png');
    expect(inline['data'], 'CCC');
  });

  test('三种协议响应解析', () {
    final AiChatResponse o = parseChatResponse(AiProtocol.openai, <String, Object?>{
      'choices': <Object?>[
        <String, Object?>{
          'message': <String, Object?>{'content': 'hello'},
        },
      ],
      'usage': <String, Object?>{'prompt_tokens': 3, 'completion_tokens': 4},
    });
    expect(o.text, 'hello');
    expect(o.inputTokens, 3);
    expect(o.outputTokens, 4);

    final AiChatResponse a = parseChatResponse(
        AiProtocol.anthropic,
        <String, Object?>{
          'content': <Object?>[
            <String, Object?>{'type': 'text', 'text': 'hi'},
          ],
          'usage': <String, Object?>{'input_tokens': 1, 'output_tokens': 2},
        });
    expect(a.text, 'hi');
    expect(a.inputTokens, 1);

    final AiChatResponse g = parseChatResponse(AiProtocol.gemini, <String, Object?>{
      'candidates': <Object?>[
        <String, Object?>{
          'content': <String, Object?>{
            'parts': <Object?>[
              <String, Object?>{'text': 'yo'},
            ],
          },
        },
      ],
      'usageMetadata': <String, Object?>{
        'promptTokenCount': 5,
        'candidatesTokenCount': 6,
      },
    });
    expect(g.text, 'yo');
    expect(g.outputTokens, 6);
  });

  test('空回复抛 FormatException', () {
    expect(
      () => parseChatResponse(AiProtocol.openai, <String, Object?>{
        'choices': <Object?>[
          <String, Object?>{
            'message': <String, Object?>{'content': '   '},
          },
        ],
      }),
      throwsFormatException,
    );
  });

  test('模型列表请求与解析', () {
    final AiHttpRequest r = buildModelsRequest(_gemini, 'k');
    expect(r.method, 'GET');
    expect(r.url.path, '/v1beta/models');
    final List<String> models = parseModelsResponse(AiProtocol.gemini, <String, Object?>{
      'models': <Object?>[
        <String, Object?>{'name': 'models/gemini-2.5-pro'},
        <String, Object?>{'name': 'models/gemini-2.5-flash'},
      ],
    });
    expect(models, <String>['gemini-2.5-pro', 'gemini-2.5-flash']);
  });

  test('OpenAI 模型列表解析', () {
    final List<String> models = parseModelsResponse(AiProtocol.openai, <String, Object?>{
      'data': <Object?>[
        <String, Object?>{'id': 'gpt-4o'},
      ],
    });
    expect(models, <String>['gpt-4o']);
  });

  test('自定义 baseUrl 去尾斜杠', () {
    final AiHttpRequest r = buildChatRequest(AiChatRequest(
      profile: const AiProfile(
        id: 'z',
        name: 'z',
        protocol: AiProtocol.openai,
        model: 'm',
        baseUrl: 'https://proxy.local/v1/',
      ),
      system: 's',
      userText: 'u',
      apiKey: 'k',
    ));
    expect(r.url.toString(), 'https://proxy.local/v1/chat/completions');
  });

  test('空 Key 不发 Authorization，有 Key 照旧带 Bearer', () {
    AiHttpRequest build(String key) => buildChatRequest(AiChatRequest(
          profile: const AiProfile(
            id: 'l',
            name: '本地网关',
            protocol: AiProtocol.openai,
            model: 'm',
            baseUrl: 'http://127.0.0.1:3425/v1',
          ),
          system: 's',
          userText: 'u',
          apiKey: key,
        ));
    expect(build('').headers.containsKey('Authorization'), isFalse);
    expect(build('  ').headers.containsKey('Authorization'), isFalse);
    expect(build('k9').headers['Authorization'], 'Bearer k9');
  });

  test('本机/局域网基址允许空 Key，公网地址不行', () {
    AiProfile withBase(String base) => AiProfile(
        id: 'x', name: 'x', protocol: AiProtocol.openai, model: 'm',
        baseUrl: base);
    for (final String base in <String>[
      'http://127.0.0.1:3425/v1',
      'http://localhost:8080/v1',
      'http://10.0.0.8:3000/v1',
      'http://192.168.1.9/v1',
      'http://172.20.1.2/v1',
      'http://[::1]:8080/v1',
    ]) {
      expect(withBase(base).allowsEmptyKey, isTrue, reason: base);
    }
    for (final String base in <String>[
      'https://api.openai.com/v1',
      'https://api.deepseek.com/v1',
      'http://8.8.8.8/v1',
      'http://172.32.0.1/v1',
      '',
    ]) {
      expect(withBase(base).allowsEmptyKey, isFalse, reason: base);
    }
  });

  test('请求体可 jsonEncode（不抛）', () {
    for (final AiProfile p in <AiProfile>[_openai, _anthropic, _gemini]) {
      final AiHttpRequest r = buildChatRequest(AiChatRequest(
        profile: p,
        system: 's',
        userText: 'u',
        imageDataUrls: const <String>['data:image/png;base64,AA'],
        apiKey: 'k',
      ));
      expect(() => jsonEncode(r.body), returnsNormally);
    }
  });
}
