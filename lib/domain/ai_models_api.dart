/// 「拉取模型列表」：三种协议的 GET 请求与响应解析（纯函数，可单测）。
///
/// 与聊天请求分开成独立文件，既让 `ai_chat_protocol.dart` 维持单文件 ≤300 行，
/// 也让「聊天」与「列举模型」两条路径各自演进、互不牵连。
library;

import 'ai_chat_protocol.dart';
import 'answer_models.dart';

/// 构造模型列表 GET 请求（三种协议地址与鉴权各不相同）。
AiHttpRequest buildModelsRequest(AiProfile profile, String apiKey) {
  final String base = profile.resolvedBaseUrl;
  return switch (profile.protocol) {
    AiProtocol.openai => AiHttpRequest(
        method: 'GET',
        url: Uri.parse('$base/models'),
        headers: <String, String>{'Authorization': 'Bearer $apiKey'},
        body: const <String, Object?>{},
      ),
    AiProtocol.anthropic => AiHttpRequest(
        method: 'GET',
        url: Uri.parse('$base/v1/models'),
        headers: <String, String>{
          'x-api-key': apiKey,
          'anthropic-version': '2023-06-01',
        },
        body: const <String, Object?>{},
      ),
    AiProtocol.gemini => AiHttpRequest(
        method: 'GET',
        url: Uri.parse('$base/v1beta/models'),
        headers: <String, String>{'x-goog-api-key': apiKey},
        body: const <String, Object?>{},
      ),
  };
}

/// 解析模型列表响应，返回模型 id 列表（Gemini 去掉 `models/` 前缀）。
List<String> parseModelsResponse(AiProtocol protocol, Map<String, Object?> json) {
  final List<String> out = <String>[];
  if (protocol == AiProtocol.gemini) {
    final Object? models = json['models'];
    if (models is List) {
      for (final Object? m in models) {
        if (m is Map && m['name'] != null) {
          out.add(m['name'].toString().replaceFirst('models/', ''));
        }
      }
    }
    return out;
  }
  final Object? data = json['data'];
  if (data is List) {
    for (final Object? m in data) {
      if (m is Map && m['id'] != null) out.add(m['id'].toString());
    }
  }
  return out;
}
