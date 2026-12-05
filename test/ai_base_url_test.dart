import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/ai_base_url.dart';
import 'package:qingdan/domain/answer_models.dart';

void main() {
  group('normalizeBaseUrl：三种协议 × 六种写法', () {
    test('OpenAI', () {
      const AiProtocol p = AiProtocol.openai;
      const String host = 'https://api.openai.com';
      expect(normalizeBaseUrl(p, ''), 'https://api.openai.com/v1');
      expect(normalizeBaseUrl(p, host), '$host/v1');
      expect(normalizeBaseUrl(p, '$host/v1'), '$host/v1');
      expect(normalizeBaseUrl(p, '$host/v1/chat/completions'),
          '$host/v1/chat/completions');
      expect(normalizeBaseUrl(p, '$host/v1/'), '$host/v1');
      expect(normalizeBaseUrl(p, '$host/v1/v1'), '$host/v1');
    });

    test('Anthropic', () {
      const AiProtocol p = AiProtocol.anthropic;
      const String host = 'https://api.anthropic.com';
      expect(normalizeBaseUrl(p, ''), 'https://api.anthropic.com');
      expect(normalizeBaseUrl(p, host), '$host/v1');
      expect(normalizeBaseUrl(p, '$host/v1'), '$host/v1');
      expect(normalizeBaseUrl(p, '$host/v1/messages'), '$host/v1/messages');
      expect(normalizeBaseUrl(p, '$host/v1/'), '$host/v1');
      expect(normalizeBaseUrl(p, '$host/v1/v1'), '$host/v1');
    });

    test('Gemini', () {
      const AiProtocol p = AiProtocol.gemini;
      const String host = 'https://generativelanguage.googleapis.com';
      const String endpoint =
          '$host/v1beta/models/gemini-2.5-pro:generateContent';
      expect(normalizeBaseUrl(p, ''),
          'https://generativelanguage.googleapis.com');
      expect(normalizeBaseUrl(p, host), '$host/v1beta');
      expect(normalizeBaseUrl(p, '$host/v1beta'), '$host/v1beta');
      expect(normalizeBaseUrl(p, endpoint), endpoint);
      expect(normalizeBaseUrl(p, '$host/v1beta/'), '$host/v1beta');
      expect(normalizeBaseUrl(p, '$host/v1beta/v1beta'), '$host/v1beta');
    });

    test('保留 host 大小写，只规范化路径', () {
      expect(normalizeBaseUrl(AiProtocol.openai, 'https://API.OpenAI.com'),
          'https://API.OpenAI.com/v1');
      expect(normalizeBaseUrl(AiProtocol.openai, 'https://API.OpenAI.com/V1'),
          'https://API.OpenAI.com/V1');
      expect(
          normalizeBaseUrl(
              AiProtocol.openai, 'https://API.OpenAI.com/V1/V1'),
          'https://API.OpenAI.com/V1');
    });

    test('大小写不敏感识别完整端点', () {
      expect(
          normalizeBaseUrl(
              AiProtocol.openai, 'https://api.openai.com/V1/Chat/Completions'),
          'https://api.openai.com/V1/Chat/Completions');
    });
  });

  group('自建网关的自定义路径不被改写', () {
    test('智谱 v4 这类非 /v1 基址保持原样', () {
      const String base = 'https://open.bigmodel.cn/api/paas/v4';
      expect(normalizeBaseUrl(AiProtocol.openai, base), base);
      expect(requestUrlFor(AiProtocol.openai, base, 'glm-4'),
          '$base/chat/completions');
      expect(modelsUrlFor(AiProtocol.openai, base), '$base/models');
    });

    test('带自定义路径的完整端点不双拼', () {
      const String full =
          'https://open.bigmodel.cn/api/paas/v4/chat/completions';
      expect(normalizeBaseUrl(AiProtocol.openai, full), full);
      expect(requestUrlFor(AiProtocol.openai, full, 'glm-4'), full);
    });

    test('代理路径下的 Anthropic 也不追加 /v1', () {
      const String base = 'https://proxy.local/anthropic';
      expect(normalizeBaseUrl(AiProtocol.anthropic, base), base);
      expect(requestUrlFor(AiProtocol.anthropic, base, 'claude-x'),
          '$base/messages');
    });
  });

  group('requestUrlFor：三种写法得到同一个最终 URL', () {
    test('OpenAI', () {
      const AiProtocol p = AiProtocol.openai;
      const String host = 'https://api.openai.com';
      const String want = '$host/v1/chat/completions';
      for (final String base in <String>[
        '',
        host,
        '$host/v1',
        '$host/v1/chat/completions',
        '$host/v1/',
        '$host/v1/v1',
      ]) {
        expect(requestUrlFor(p, base, 'gpt-4o'), want, reason: base);
      }
    });

    test('Anthropic', () {
      const AiProtocol p = AiProtocol.anthropic;
      const String host = 'https://api.anthropic.com';
      const String want = '$host/v1/messages';
      for (final String base in <String>[
        '',
        host,
        '$host/v1',
        '$host/v1/messages',
        '$host/v1/',
        '$host/v1/v1',
      ]) {
        expect(requestUrlFor(p, base, 'claude-x'), want, reason: base);
      }
    });

    test('Gemini', () {
      const AiProtocol p = AiProtocol.gemini;
      const String host = 'https://generativelanguage.googleapis.com';
      const String model = 'gemini-2.5-pro';
      const String want = '$host/v1beta/models/$model:generateContent';
      for (final String base in <String>[
        '',
        host,
        '$host/v1beta',
        '$host/v1beta/models/$model:generateContent',
        '$host/v1beta/',
        '$host/v1beta/v1beta',
      ]) {
        expect(requestUrlFor(p, base, model), want, reason: base);
      }
    });

    test('请求 URL 保留 host 大小写', () {
      expect(
          requestUrlFor(
              AiProtocol.openai, 'https://API.OpenAI.com/v1', 'gpt-4o'),
          'https://API.OpenAI.com/v1/chat/completions');
    });
  });

  group('modelsUrlFor：与聊天共用基址归一', () {
    test('OpenAI', () {
      expect(modelsUrlFor(AiProtocol.openai, 'https://api.openai.com'),
          'https://api.openai.com/v1/models');
      expect(
          modelsUrlFor(AiProtocol.openai,
              'https://api.openai.com/v1/chat/completions'),
          'https://api.openai.com/v1/models');
    });

    test('Anthropic（默认基址没有 /v1）', () {
      expect(modelsUrlFor(AiProtocol.anthropic, ''),
          'https://api.anthropic.com/v1/models');
      expect(modelsUrlFor(AiProtocol.anthropic, 'https://api.anthropic.com'),
          'https://api.anthropic.com/v1/models');
    });

    test('Gemini（完整端点回落到版本根）', () {
      expect(modelsUrlFor(AiProtocol.gemini, ''),
          'https://generativelanguage.googleapis.com/v1beta/models');
      expect(
          modelsUrlFor(AiProtocol.gemini,
              'https://generativelanguage.googleapis.com/v1beta/models/gemini-x:generateContent'),
          'https://generativelanguage.googleapis.com/v1beta/models');
    });
  });
}
