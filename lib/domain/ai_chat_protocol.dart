/// 三种 AI 协议的请求体构造与响应解析（纯函数，无 IO，可单测）。
///
/// 覆盖：OpenAI Chat Completions、Anthropic Messages、Gemini generateContent。
/// 图片一律用内联 data URL（`data:image/png;base64,...`），三家各自转成自家格式：
/// OpenAI 直接收 data URL；Anthropic 要 `{type: base64, media_type, data}`；
/// Gemini 要 `{mime_type, data}`。
library;

import 'ai_base_url.dart';
import 'answer_models.dart';

/// 一次发往模型的请求（已归一，与协议无关）。
class AiChatRequest {
  const AiChatRequest({
    required this.profile,
    required this.system,
    required this.userText,
    this.imageDataUrls = const <String>[],
    this.jsonMode = false,
    this.apiKey = '',
    this.maxTokens,
  });

  final AiProfile profile;
  final String system;
  final String userText;
  final List<String> imageDataUrls;

  /// 要求模型返回 JSON（OpenAI 用 response_format，另两家靠提示词）。
  final bool jsonMode;

  /// 由调用方从系统凭据库取出后传入，**不落日志**。
  final String apiKey;

  /// 输出上限。null = 各协议默认（OpenAI 不传，Anthropic 1024）。
  /// 模型探测用 1，只验证链路，不关心内容。
  final int? maxTokens;
}

/// 构造好的 HTTP 请求。
class AiHttpRequest {
  const AiHttpRequest({
    required this.url,
    required this.headers,
    required this.body,
    this.formBody,
    this.method = 'POST',
  });

  final Uri url;
  final Map<String, String> headers;
  final Map<String, Object?> body;

  /// 表单型请求体（`application/x-www-form-urlencoded`）。非空时原样发出，
  /// 不再 JSON 编码——ICodeF 这类老题库只认 `question=...`。
  final String? formBody;
  final String method;
}

/// 解析出的模型回复。
class AiChatResponse {
  const AiChatResponse({
    required this.text,
    this.inputTokens = 0,
    this.outputTokens = 0,
  });

  final String text;
  final int inputTokens;
  final int outputTokens;
}

/// 按协议构造 HTTP 请求。
AiHttpRequest buildChatRequest(AiChatRequest req) => switch (req.profile.protocol) {
      AiProtocol.openai => _openAi(req),
      AiProtocol.anthropic => _anthropic(req),
      AiProtocol.gemini => _gemini(req),
    };

/// 按协议解析响应体（已 `jsonDecode` 成 Map）。
///
/// 结构不符时抛 [FormatException]；调用方据此记「失败」，不静默返回空串。
AiChatResponse parseChatResponse(AiProtocol protocol, Map<String, Object?> json) {
  final (String text, int inTok, int outTok) = switch (protocol) {
    AiProtocol.openai => _parseOpenAi(json),
    AiProtocol.anthropic => _parseAnthropic(json),
    AiProtocol.gemini => _parseGemini(json),
  };
  if (text.trim().isEmpty) {
    throw const FormatException('模型返回为空');
  }
  return AiChatResponse(text: text, inputTokens: inTok, outputTokens: outTok);
}

// ---------------------------------------------------------------------------
// OpenAI
// ---------------------------------------------------------------------------

AiHttpRequest _openAi(AiChatRequest req) {
  final AiProfile p = req.profile;
  final Map<String, Object?> body = <String, Object?>{
    'model': p.model,
    'temperature': p.temperature,
    'messages': <Map<String, Object?>>[
      <String, Object?>{'role': 'system', 'content': req.system},
      <String, Object?>{
        'role': 'user',
        'content': req.imageDataUrls.isEmpty
            ? req.userText
            : <Map<String, Object?>>[
                <String, Object?>{'type': 'text', 'text': req.userText},
                for (final String url in req.imageDataUrls)
                  <String, Object?>{
                    'type': 'image_url',
                    'image_url': <String, Object?>{'url': url},
                  },
              ],
      },
    ],
  };
  if (req.jsonMode) {
    body['response_format'] = <String, Object?>{'type': 'json_object'};
  }
  if (req.maxTokens != null) body['max_tokens'] = req.maxTokens;
  final Map<String, String> headers = <String, String>{
    'Content-Type': 'application/json',
  };
  // 空 Key 就不发 Authorization：本机/局域网网关不校验鉴权，
  // 一个只有 `Bearer ` 的头反而会被某些实现判成非法凭据。
  if (req.apiKey.trim().isNotEmpty) {
    headers['Authorization'] = 'Bearer ${req.apiKey}';
  }
  return AiHttpRequest(
    url: Uri.parse(requestUrlFor(p.protocol, p.baseUrl, p.model)),
    headers: headers,
    body: body,
  );
}

(String, int, int) _parseOpenAi(Map<String, Object?> json) {
  final Object? choices = json['choices'];
  if (choices is! List || choices.isEmpty) {
    throw const FormatException('OpenAI 响应缺少 choices');
  }
  final Object? first = choices.first;
  if (first is! Map) throw const FormatException('OpenAI choices 结构异常');
  final Object? message = first['message'];
  final Object? content = message is Map ? message['content'] : null;
  final int inTok = _intOf(json['usage'], 'prompt_tokens');
  final int outTok = _intOf(json['usage'], 'completion_tokens');
  return (_contentToString(content), inTok, outTok);
}

// ---------------------------------------------------------------------------
// Anthropic
// ---------------------------------------------------------------------------

AiHttpRequest _anthropic(AiChatRequest req) {
  final AiProfile p = req.profile;
  final List<Map<String, Object?>> content = <Map<String, Object?>>[
    <String, Object?>{'type': 'text', 'text': req.userText},
    for (final String url in req.imageDataUrls) _anthropicImage(url),
  ];
  return AiHttpRequest(
    url: Uri.parse(requestUrlFor(p.protocol, p.baseUrl, p.model)),
    headers: <String, String>{
      'Content-Type': 'application/json',
      'x-api-key': req.apiKey,
      'anthropic-version': '2023-06-01',
    },
    body: <String, Object?>{
      'model': p.model,
      'max_tokens': req.maxTokens ?? 1024,
      'temperature': p.temperature,
      'system': req.system,
      'messages': <Map<String, Object?>>[
        <String, Object?>{'role': 'user', 'content': content},
      ],
    },
  );
}

(String, int, int) _parseAnthropic(Map<String, Object?> json) {
  final Object? content = json['content'];
  if (content is! List || content.isEmpty) {
    throw const FormatException('Anthropic 响应缺少 content');
  }
  final Object? first = content.first;
  final Object? text = first is Map ? first['text'] : null;
  final int inTok = _intOf(json['usage'], 'input_tokens');
  final int outTok = _intOf(json['usage'], 'output_tokens');
  return (text?.toString() ?? '', inTok, outTok);
}

// ---------------------------------------------------------------------------
// Gemini
// ---------------------------------------------------------------------------

AiHttpRequest _gemini(AiChatRequest req) {
  final AiProfile p = req.profile;
  final List<Map<String, Object?>> parts = <Map<String, Object?>>[
    <String, Object?>{'text': '${req.system}\n\n${req.userText}'},
    for (final String url in req.imageDataUrls)
      <String, Object?>{'inline_data': _splitDataUrl(url)},
  ];
  return AiHttpRequest(
    url: Uri.parse(requestUrlFor(p.protocol, p.baseUrl, p.model)),
    headers: <String, String>{
      'Content-Type': 'application/json',
      'x-goog-api-key': req.apiKey,
    },
    body: <String, Object?>{
      'contents': <Map<String, Object?>>[
        <String, Object?>{'role': 'user', 'parts': parts},
      ],
      'generationConfig': <String, Object?>{
        'temperature': p.temperature,
        if (req.jsonMode) 'responseMimeType': 'application/json',
        if (req.maxTokens != null) 'maxOutputTokens': req.maxTokens,
      },
    },
  );
}

(String, int, int) _parseGemini(Map<String, Object?> json) {
  final Object? candidates = json['candidates'];
  if (candidates is! List || candidates.isEmpty) {
    throw const FormatException('Gemini 响应缺少 candidates');
  }
  final Object? first = candidates.first;
  final Object? content = first is Map ? first['content'] : null;
  final Object? parts = content is Map ? content['parts'] : null;
  if (parts is! List || parts.isEmpty) {
    throw const FormatException('Gemini 响应缺少 parts');
  }
  final StringBuffer buffer = StringBuffer();
  for (final Object? part in parts) {
    if (part is Map && part['text'] != null) buffer.write(part['text']);
  }
  final Object? usage = json['usageMetadata'];
  final int inTok = _intOf(usage, 'promptTokenCount');
  final int outTok = _intOf(usage, 'candidatesTokenCount');
  return (buffer.toString(), inTok, outTok);
}

// ---------------------------------------------------------------------------
// 公共
// ---------------------------------------------------------------------------

/// Anthropic 的图片块：`{type: image, source: {type: base64, media_type, data}}`。
Map<String, Object?> _anthropicImage(String url) {
  final Map<String, Object?> split = _splitDataUrl(url);
  return <String, Object?>{
    'type': 'image',
    'source': <String, Object?>{
      'type': 'base64',
      'media_type': split['mime_type'],
      'data': split['data'],
    },
  };
}

/// `data:image/png;base64,XXXX` → `{mime_type, data}`（Gemini 键名）。
Map<String, Object?> _splitDataUrl(String url) {
  if (!url.startsWith('data:')) {
    return <String, Object?>{'mime_type': 'image/png', 'data': url};
  }
  final int comma = url.indexOf(',');
  if (comma < 0) {
    return <String, Object?>{'mime_type': 'image/png', 'data': url};
  }
  final String meta = url.substring(5, comma); // image/png;base64
  final String mime = meta.split(';').first;
  return <String, Object?>{
    'mime_type': mime.isEmpty ? 'image/png' : mime,
    'data': url.substring(comma + 1),
  };
}

int _intOf(Object? map, String key) {
  if (map is Map) {
    final Object? v = map[key];
    if (v is int) return v;
    if (v is num) return v.toInt();
  }
  return 0;
}

String _contentToString(Object? content) {
  if (content == null) return '';
  if (content is String) return content;
  if (content is List) {
    final StringBuffer b = StringBuffer();
    for (final Object? part in content) {
      if (part is Map && part['text'] != null) b.write(part['text']);
    }
    return b.toString();
  }
  return content.toString();
}
