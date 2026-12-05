import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/ai_model_probe.dart';
import 'package:qingdan/domain/answer_models.dart';

const AiProfile _openai =
    AiProfile(id: 'o', name: 'o', protocol: AiProtocol.openai, model: 'gpt-x');
const AiProfile _anthropic = AiProfile(
    id: 'a', name: 'a', protocol: AiProtocol.anthropic, model: 'claude-x');
const AiProfile _gemini =
    AiProfile(id: 'g', name: 'g', protocol: AiProtocol.gemini, model: 'gem-x');

void main() {
  test('文本探测：三种协议都带 max_tokens=1', () {
    final AiHttpRequest o = buildChatRequest(chatProbeRequest(_openai, 'k'));
    expect(o.body['max_tokens'], 1);
    final AiHttpRequest a =
        buildChatRequest(chatProbeRequest(_anthropic, 'k'));
    expect(a.body['max_tokens'], kChatProbeMaxTokens);
    final AiHttpRequest g = buildChatRequest(chatProbeRequest(_gemini, 'k'));
    final Map<String, dynamic> gen =
        (g.body['generationConfig'] as Map).cast<String, dynamic>();
    expect(gen['maxOutputTokens'], kChatProbeMaxTokens);
  });

  test('视觉探测：内置纯色图进入请求体', () {
    final AiHttpRequest o =
        buildChatRequest(visionProbeRequest(_openai, 'k'));
    final List<dynamic> messages = o.body['messages'] as List<dynamic>;
    final List<dynamic> content =
        (messages.last as Map)['content'] as List<dynamic>;
    expect((content.last as Map)['type'], 'image_url');
    expect(
        ((content.last as Map)['image_url'] as Map)['url'],
        kVisionProbeImageDataUrl);
  });

  test('内置图是 64×64 PNG', () {
    final List<int> bytes =
        base64Decode(kVisionProbeImageDataUrl.split(',').last);
    expect(bytes.sublist(0, 8), <int>[137, 80, 78, 71, 13, 10, 26, 10]);
    final int w =
        (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
    final int h =
        (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];
    expect(w, 64);
    expect(h, 64);
  });

  test('evaluateChatReply：状态码与响应结构', () {
    expect(
        evaluateChatReply(AiProtocol.openai, 401, 'no').status,
        ModelProbeStatus.unavailable);
    expect(
        evaluateChatReply(AiProtocol.openai, 401, 'no').reason, contains('401'));
    expect(
        evaluateChatReply(AiProtocol.openai, 200, 'not-json').status,
        ModelProbeStatus.unavailable);
    expect(
        evaluateChatReply(AiProtocol.openai, 200, '{"choices":[]}').status,
        ModelProbeStatus.unavailable);

    final Map<String, String> bodies = <String, String>{
      'openai': jsonEncode(<String, Object?>{
        'choices': <Object?>[
          <String, Object?>{
            'message': <String, Object?>{'content': 'ok'},
          },
        ],
      }),
      'anthropic': jsonEncode(<String, Object?>{
        'content': <Object?>[
          <String, Object?>{'type': 'text', 'text': 'ok'},
        ],
      }),
      'gemini': jsonEncode(<String, Object?>{
        'candidates': <Object?>[
          <String, Object?>{
            'content': <String, Object?>{
              'parts': <Object?>[
                <String, Object?>{'text': 'ok'},
              ],
            },
          },
        ],
      }),
    };
    expect(
        evaluateChatReply(AiProtocol.openai, 200, bodies['openai']!).status,
        ModelProbeStatus.chatOk);
    expect(
        evaluateChatReply(AiProtocol.anthropic, 200, bodies['anthropic']!)
            .status,
        ModelProbeStatus.chatOk);
    expect(
        evaluateChatReply(AiProtocol.gemini, 200, bodies['gemini']!).status,
        ModelProbeStatus.chatOk);
  });

  test('evaluateVisionReply：答对颜色才算可看图', () {
    String openAiText(String text) => jsonEncode(<String, Object?>{
          'choices': <Object?>[
            <String, Object?>{
              'message': <String, Object?>{'content': text},
            },
          ],
        });
    expect(
        evaluateVisionReply(AiProtocol.openai, 200, openAiText('图中是红色'))
            .status,
        ModelProbeStatus.visionOk);
    expect(
        evaluateVisionReply(AiProtocol.openai, 200, openAiText('Red')).status,
        ModelProbeStatus.visionOk);
    final ModelProbeResult wrong =
        evaluateVisionReply(AiProtocol.openai, 200, openAiText('蓝色'));
    expect(wrong.status, ModelProbeStatus.chatOk);
    expect(wrong.reason, isNotEmpty);
    expect(
        evaluateVisionReply(AiProtocol.openai, 400, '{}').status,
        ModelProbeStatus.unavailable);
  });

  test('探测缓存：24h 内有效，过期/坏数据返回 null', () {
    final DateTime now = DateTime(2026, 11, 30, 12);
    const ModelProbeResult r =
        ModelProbeResult(ModelProbeStatus.visionOk, '可看图');
    final String raw = encodeProbeCache(r, now);
    final ModelProbeResult? fresh = decodeProbeCache(
        raw, now: now.add(const Duration(hours: 23)));
    expect(fresh?.status, ModelProbeStatus.visionOk);
    expect(fresh?.reason, '可看图');
    expect(
        decodeProbeCache(raw, now: now.add(const Duration(hours: 25))), isNull);
    expect(decodeProbeCache('oops', now: now), isNull);
    expect(
        decodeProbeCache(
            encodeProbeCache(ModelProbeResult.untested, now), now: now),
        isNull);
    // 时钟回拨也视为失效。
    expect(
        decodeProbeCache(raw, now: now.subtract(const Duration(minutes: 1))),
        isNull);
  });

  test('缓存键按配置与模型区分', () {
    expect(probeCacheKey('p1', 'gpt-4o'), 'answer.ai.probe.p1.gpt-4o');
    expect(probeCacheKey('p1', 'gpt-4o'),
        isNot(probeCacheKey('p1', 'gpt-4o-mini')));
  });
}
