/// 模型探测：构造「最小文本请求」与「纯色图视觉请求」，并把回复判成状态。
///
/// 这里只做纯逻辑（请求构造 + 结果判定 + 24h 缓存编解码），不直接发网络；
/// 实际发送由设置页用 `IoAiTransport` 完成，探测逻辑因此可离线单测。
library;

import 'dart:convert';

import 'ai_chat_protocol.dart';
import 'answer_models.dart';

/// 64×64 纯色图（RGB 220,40,40，偏红），问模型「什么颜色」验证视觉通道。
/// 图片以 base64 常量内置，不读磁盘、不引入新依赖。
const String kVisionProbeImageDataUrl =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAIAAAAlC+aJAAAAT0lEQVR42u3PQQkAAAgEsItz/fMYxgi+hcEKLNO+FgEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQGBywLzk8EPlvGqjQAAAABJRU5ErkJggg==';

/// 视觉探测的判定词（大小写不敏感，命中其一即算答对）。
const List<String> kVisionProbeAnswers = <String>['红', 'red'];

/// 文本探测的 max_tokens：只验证链路与鉴权，不关心内容。
const int kChatProbeMaxTokens = 1;

/// 模型可用性状态。
enum ModelProbeStatus { untested, chatOk, visionOk, unavailable }

/// 一次探测的结果：状态 + 简短原因（不可用/未识别颜色时说明）。
class ModelProbeResult {
  const ModelProbeResult(this.status, [this.reason = '']);

  final ModelProbeStatus status;
  final String reason;

  bool get chatOk =>
      status == ModelProbeStatus.chatOk || status == ModelProbeStatus.visionOk;

  static const ModelProbeResult untested =
      ModelProbeResult(ModelProbeStatus.untested);
}

/// 文本探测请求：要求只回 ok，限制 1 token。
AiChatRequest chatProbeRequest(AiProfile profile, String apiKey) =>
    AiChatRequest(
      profile: profile,
      system: '只回复 ok 两个字母。',
      userText: 'ping',
      apiKey: apiKey,
      maxTokens: kChatProbeMaxTokens,
    );

/// 视觉探测请求：内置纯色图，问颜色。
AiChatRequest visionProbeRequest(AiProfile profile, String apiKey) =>
    AiChatRequest(
      profile: profile,
      system: '你看图说话，只回答图中主体颜色。',
      userText: '图中是什么颜色？只回答颜色名。',
      imageDataUrls: const <String>[kVisionProbeImageDataUrl],
      apiKey: apiKey,
      maxTokens: 8,
    );

/// 判定文本探测回复：2xx 且结构里确实有内容，才算「可聊天」。
ModelProbeResult evaluateChatReply(
    AiProtocol protocol, int statusCode, String body) {
  if (statusCode < 200 || statusCode >= 300) {
    return ModelProbeResult(
        ModelProbeStatus.unavailable, '服务返回 $statusCode');
  }
  final Map<String, Object?>? json = _tryDecode(body);
  if (json == null) {
    return const ModelProbeResult(ModelProbeStatus.unavailable, '响应不是 JSON');
  }
  final bool shaped = switch (protocol) {
    AiProtocol.openai => _nonEmptyList(json['choices']),
    AiProtocol.anthropic => _nonEmptyList(json['content']),
    AiProtocol.gemini => _nonEmptyList(json['candidates']),
  };
  if (!shaped) {
    return const ModelProbeResult(ModelProbeStatus.unavailable, '响应结构异常');
  }
  return const ModelProbeResult(ModelProbeStatus.chatOk);
}

/// 判定视觉探测回复：先验链路，再看回复里是否出现颜色词。
///
/// 未答对时返回 [ModelProbeStatus.chatOk]（链路通但看不了图），
/// 状态码 / 网络失败返回 [ModelProbeStatus.unavailable]。
ModelProbeResult evaluateVisionReply(
    AiProtocol protocol, int statusCode, String body) {
  if (statusCode < 200 || statusCode >= 300) {
    return ModelProbeResult(
        ModelProbeStatus.unavailable, '图片通道：服务返回 $statusCode');
  }
  final Map<String, Object?>? json = _tryDecode(body);
  if (json == null) {
    return const ModelProbeResult(
        ModelProbeStatus.unavailable, '图片通道：响应不是 JSON');
  }
  final String text;
  try {
    text = parseChatResponse(protocol, json).text;
  } on FormatException {
    return const ModelProbeResult(
        ModelProbeStatus.unavailable, '图片通道：没有回复内容');
  }
  final String lower = text.toLowerCase();
  final bool hit =
      kVisionProbeAnswers.any((String a) => lower.contains(a.toLowerCase()));
  return hit
      ? const ModelProbeResult(ModelProbeStatus.visionOk)
      : const ModelProbeResult(ModelProbeStatus.chatOk, '未识别颜色');
}

/// 某份配置下某个模型的缓存键。
String probeCacheKey(String profileId, String model) =>
    'answer.ai.probe.$profileId.$model';

/// 缓存值：`{"t":毫秒时间戳,"s":状态名,"r":原因}`。
String encodeProbeCache(ModelProbeResult result, DateTime at) =>
    jsonEncode(<String, Object?>{
      't': at.millisecondsSinceEpoch,
      's': result.status.name,
      'r': result.reason,
    });

/// 解析缓存；过期（默认 24h）、时钟回拨、坏数据一律返回 null。
ModelProbeResult? decodeProbeCache(
  String raw, {
  required DateTime now,
  Duration ttl = const Duration(hours: 24),
}) {
  final Object? decoded = _tryDecodeObject(raw);
  if (decoded is! Map) return null;
  final Object? t = decoded['t'];
  if (t is! num) return null;
  final DateTime at = DateTime.fromMillisecondsSinceEpoch(t.toInt());
  if (now.isBefore(at) || now.difference(at) >= ttl) return null;
  final ModelProbeStatus status = ModelProbeStatus.values.firstWhere(
    (ModelProbeStatus s) => s.name == decoded['s'],
    orElse: () => ModelProbeStatus.untested,
  );
  if (status == ModelProbeStatus.untested) return null;
  return ModelProbeResult(status, (decoded['r'] as String?) ?? '');
}

bool _nonEmptyList(Object? value) => value is List && value.isNotEmpty;

Map<String, Object?>? _tryDecode(String body) {
  final Object? decoded = _tryDecodeObject(body);
  if (decoded is Map) return decoded.cast<String, Object?>();
  return null;
}

Object? _tryDecodeObject(String raw) {
  try {
    return jsonDecode(raw);
  } on FormatException {
    return null;
  }
}
