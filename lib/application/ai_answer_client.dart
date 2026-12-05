/// AI 答题的 HTTP 客户端：真实发请求、按协议解析、失败重试。
///
/// 传输层抽成 [AiTransport]，单测注入假实现即可离线验证重试与解析，
/// 不必打真网络（与 `ChaoxingClient` 的注入点同思路）。
/// **任何异常信息都不得包含 Key**：本类只在 headers 里用 Key，不把它拼进错误串。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/ai_models_api.dart';
import 'package:qingdan/domain/answer_models.dart';

/// 一次 HTTP 往返的结果。
class AiHttpReply {
  const AiHttpReply({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

/// 传输层接口。
abstract class AiTransport {
  Future<AiHttpReply> send(AiHttpRequest request, {Duration timeout});
}

/// 生产实现：dart:io（与 `ChaoxingClient` 同一套，不引入新依赖）。
class IoAiTransport implements AiTransport {
  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);

  @override
  Future<AiHttpReply> send(AiHttpRequest request,
      {Duration timeout = const Duration(seconds: 60)}) async {
    final HttpClientRequest req = await _client
        .openUrl(request.method, request.url)
        .timeout(const Duration(seconds: 10));
    request.headers.forEach(req.headers.set);
    if (request.method != 'GET') {
      final Object rawBody = request.formBody ?? request.body;
      final List<int> payload = rawBody is String
          ? utf8.encode(rawBody)
          : utf8.encode(jsonEncode(rawBody));
      // 显式声明长度：不设的话 dart:io 走 chunked，不少自建题库服务端
      // （只读 Content-Length 的简易实现）会收到空 body 而静默返回「没命中」。
      req.contentLength = payload.length;
      req.add(payload);
    }
    final HttpClientResponse res = await req.close().timeout(timeout);
    final String body = await res
        .transform(const Utf8Decoder(allowMalformed: true))
        .join()
        .timeout(timeout);
    return AiHttpReply(statusCode: res.statusCode, body: body);
  }
}

/// 调用失败（网络/状态码/结构），[message] 已脱敏，可直接进日志与 UI。
class AiAnswerException implements Exception {
  const AiAnswerException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 一次答题调用的结果。
class AiAnswerResult {
  const AiAnswerResult({
    required this.answer,
    required this.inputTokens,
    required this.outputTokens,
  });

  final String answer;
  final int inputTokens;
  final int outputTokens;
}

/// 连通性测试结果。
class ConnectivityResult {
  const ConnectivityResult({
    required this.ok,
    required this.message,
    this.elapsed = Duration.zero,
    this.model = '',
  });

  final bool ok;
  final String message;
  final Duration elapsed;
  final String model;
}

/// 视觉测试结果。
class VisionResult {
  const VisionResult({required this.ok, required this.message});

  final bool ok;
  final String message;
}

class AiAnswerClient {
  AiAnswerClient({AiTransport? transport, Future<void> Function(Duration)? sleep})
      : _transport = transport ?? IoAiTransport(),
        _sleep = sleep ?? Future<void>.delayed;

  final AiTransport _transport;
  final Future<void> Function(Duration) _sleep;

  /// 重试退避：1s / 2s / 4s（最多 3 次重试）。
  static const List<Duration> kBackoff = <Duration>[
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
  ];

  /// 单次请求的上限：45 秒。
  ///
  /// 真机踩过：一道看图题卡住时，60 秒 × 4 次（含退避）要近 4 分钟，整卷被
  /// 拖死。带图的长题确实会超过 45 秒，但**超时重试同一条请求没有意义**
  /// ——同样的输入超时一次，多半还会超时。所以超时只再试一次，其余错误
  /// 仍按 [kBackoff] 退避重试。
  static const Duration kChatTimeout = Duration(seconds: 45);

  /// 超时后的重试次数（不含第一次）。
  static const int kTimeoutRetries = 1;

  /// 发一条文本请求，返回模型原文。429/5xx 重试，其余状态码直接失败。
  Future<AiAnswerResult> complete(AiChatRequest request) async {
    final AiHttpRequest http = buildChatRequest(request);
    Object? lastError;
    int timeouts = 0;
    for (int attempt = 0; attempt <= kBackoff.length; attempt++) {
      try {
        final AiHttpReply reply =
            await _transport.send(http, timeout: kChatTimeout);
        if (_retryable(reply.statusCode)) {
          lastError = AiAnswerException('服务返回 ${reply.statusCode}');
          if (attempt < kBackoff.length) {
            await _sleep(kBackoff[attempt]);
            continue;
          }
          throw lastError;
        }
        if (reply.statusCode < 200 || reply.statusCode >= 300) {
          throw AiAnswerException('服务返回 ${reply.statusCode}');
        }
        final Map<String, Object?> json = _decode(reply.body);
        final AiChatResponse parsed =
            parseChatResponse(request.profile.protocol, json);
        return AiAnswerResult(
          answer: parsed.text,
          inputTokens: parsed.inputTokens,
          outputTokens: parsed.outputTokens,
        );
      } on AiAnswerException catch (e) {
        lastError = e;
        if (attempt < kBackoff.length) {
          await _sleep(kBackoff[attempt]);
          continue;
        }
        rethrow;
      } on TimeoutException {
        timeouts++;
        lastError = AiAnswerException(
            '请求超时（${kChatTimeout.inSeconds} 秒），已重试 $timeouts 次');
        // 超时只补一次，且不退避：再等下去只会把整卷拖得更久。
        if (timeouts <= kTimeoutRetries) {
          continue;
        }
        break;
      } on SocketException {
        lastError = const AiAnswerException('网络不可达');
        if (attempt < kBackoff.length) {
          await _sleep(kBackoff[attempt]);
          continue;
        }
      } on FormatException catch (e) {
        throw AiAnswerException('响应结构异常：${e.message}');
      }
    }
    throw AiAnswerException('$lastError');
  }

  /// 连通性测试：最短的一条文本请求，验证协议与鉴权。
  Future<ConnectivityResult> testConnectivity(
      AiProfile profile, String apiKey) async {
    final Stopwatch sw = Stopwatch()..start();
    try {
      await complete(AiChatRequest(
        profile: profile,
        system: '只回复 ok 两个字母。',
        userText: 'ping',
        apiKey: apiKey,
      ));
      sw.stop();
      return ConnectivityResult(
        ok: true,
        message: '连通正常',
        elapsed: sw.elapsed,
        model: profile.model,
      );
    } on AiAnswerException catch (e) {
      return ConnectivityResult(ok: false, message: e.message);
    }
  }

  /// 图片识别测试：用内置一张测试图验证视觉通道是否可用。
  Future<VisionResult> testVision(
      AiProfile profile, String apiKey, String imageDataUrl) async {
    try {
      await complete(AiChatRequest(
        profile: profile,
        system: '你看图说话，只回复图中出现的文字。',
        userText: '图中写了什么字？直接回答文字本身。',
        imageDataUrls: <String>[imageDataUrl],
        apiKey: apiKey,
      ));
      return const VisionResult(ok: true, message: '图片通道可用');
    } on AiAnswerException catch (e) {
      return VisionResult(ok: false, message: '图片识别失败：${e.message}');
    }
  }

  /// 拉取模型列表（OpenAI `/models`、Anthropic `/v1/models`、Gemini `/v1beta/models`）。
  Future<List<String>> listModels(AiProfile profile, String apiKey) async {
    final AiHttpRequest http = buildModelsRequest(profile, apiKey);
    final AiHttpReply reply =
        await _transport.send(http, timeout: const Duration(seconds: 20));
    if (reply.statusCode < 200 || reply.statusCode >= 300) {
      throw AiAnswerException('拉取模型失败：服务返回 ${reply.statusCode}');
    }
    final Map<String, Object?> json = _decode(reply.body);
    final List<String> models = parseModelsResponse(profile.protocol, json);
    models.sort();
    return models;
  }

  static bool _retryable(int status) => status == 429 || status >= 500;

  static Map<String, Object?> _decode(String body) {
    final Object? decoded = jsonDecode(body);
    if (decoded is! Map) throw const FormatException('响应不是 JSON 对象');
    return decoded.cast<String, Object?>();
  }
}
