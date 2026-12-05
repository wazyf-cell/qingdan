/// 接口基址归一：把「域名 / 带版本 / 完整端点」三种写法折算成同一份基址，
/// 并给出真正要请求的完整 URL。纯函数，无 IO，可单测。
///
/// 背景：设置页允许用户填 `https://api.openai.com`、`.../v1` 或完整端点，
/// 旧实现只去尾斜杠就拼 `/chat/completions`，前两种会 404 或拼出双前缀。
/// 这里让「基址归一」与「最终 URL」共用同一套规则：设置页预览与实际请求
/// 都调 [requestUrlFor]，避免两处各走一套。
library;

import 'answer_models.dart';

const String _openAiEndpoint = '/chat/completions';
const String _anthropicEndpoint = '/messages';
const String _geminiEndpoint = ':generateContent';

/// 协议对应的版本路径段。
String _versionSegment(AiProtocol protocol) => switch (protocol) {
      AiProtocol.openai || AiProtocol.anthropic => '/v1',
      AiProtocol.gemini => '/v1beta',
    };

/// 用户是否直接贴了协议的完整端点（`/chat/completions`、`/messages`、
/// `:generateContent`）。大小写不敏感，传入的已是小写串。
bool _endsWithEndpoint(AiProtocol protocol, String lower) => switch (protocol) {
      AiProtocol.openai => lower.endsWith(_openAiEndpoint),
      AiProtocol.anthropic => lower.endsWith(_anthropicEndpoint),
      AiProtocol.gemini => lower.endsWith(_geminiEndpoint.toLowerCase()),
    };

String _stripTrailingSlashes(String s) {
  String out = s;
  while (out.endsWith('/')) {
    out = out.substring(0, out.length - 1);
  }
  return out;
}

/// 把相邻重复的版本段折叠成一个（`/v1/v1` → `/v1`），大小写不敏感。
String _collapseVersion(String s, String version) {
  final String lowerVer = version.toLowerCase();
  String out = s;
  while (true) {
    final int at = out.toLowerCase().indexOf('$lowerVer$lowerVer');
    if (at < 0) break;
    out = out.substring(0, at) + out.substring(at + version.length);
  }
  return out;
}

/// URL 是否带路径段（只有 host 才算「没写路径」）。
///
/// 用来区分两种输入：`https://api.openai.com`（用户只填了域名，替他补 `/v1`）
/// 与 `https://open.bigmodel.cn/api/paas/v4`（用户显式写了版本路径，别动它）。
bool _hasPath(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return true;
  final String path = uri.path;
  return path.isNotEmpty && path != '/';
}

/// 确保结尾带版本段；已带则不重复补。
///
/// 只在用户**没写路径**时补：显式写了 `/api/paas/v4` 这类非 `/v1` 基址的
/// 自建网关（智谱、各类中转）不能被改写成 `/v4/v1`，那会 404。
String _ensureVersion(String s, String version) {
  final String collapsed = _collapseVersion(s, version);
  if (collapsed.toLowerCase().endsWith(version.toLowerCase())) {
    return collapsed;
  }
  if (_hasPath(collapsed)) return collapsed;
  return '$collapsed$version';
}

/// 归一后的基址。
///
/// - 空输入 → 协议默认基址（不带尾斜杠）。
/// - 完整端点 → 原样返回（仅去尾斜杠），不改。
/// - 只有域名 / 路径 → 补齐版本段（openai / anthropic 补 `/v1`，
///   gemini 补 `/v1beta`）。
/// - 重复版本段折叠（`/v1/v1` → `/v1`）。
/// - 末尾斜杠统一去掉；匹配大小写不敏感，但保留用户输入的 host 大小写。
String normalizeBaseUrl(AiProtocol protocol, String input) {
  final String trimmed = input.trim();
  if (trimmed.isEmpty) return AiProfile.defaultBaseUrl(protocol);
  final String stripped = _stripTrailingSlashes(trimmed);
  if (_endsWithEndpoint(protocol, stripped.toLowerCase())) return stripped;
  return _ensureVersion(stripped, _versionSegment(protocol));
}

/// 版本根：完整端点去掉端点后缀后的部分，并保证带版本段。
String _versionRoot(AiProtocol protocol, String normalized) {
  final String lower = normalized.toLowerCase();
  String root = normalized;
  if (_endsWithEndpoint(protocol, lower)) {
    if (protocol == AiProtocol.gemini) {
      // Gemini 端点形如 `/v1beta/models/{model}:generateContent`，
      // 从 `/models/` 处截断才是版本根。
      final int at = lower.indexOf('/models/');
      root = at >= 0 ? normalized.substring(0, at) : normalized;
    } else {
      final String endpoint = switch (protocol) {
        AiProtocol.openai => _openAiEndpoint,
        AiProtocol.anthropic => _anthropicEndpoint,
        AiProtocol.gemini => _geminiEndpoint,
      };
      root = normalized.substring(0, normalized.length - endpoint.length);
    }
  }
  return _ensureVersion(_stripTrailingSlashes(root), _versionSegment(protocol));
}

/// 最终请求 URL（设置页预览与实际请求的唯一事实来源）。
///
/// `model` 只在 Gemini 的路径里出现；OpenAI / Anthropic 的模型名走请求体。
String requestUrlFor(AiProtocol protocol, String baseUrl, String model) {
  final String root =
      _versionRoot(protocol, normalizeBaseUrl(protocol, baseUrl));
  final String m = model.trim();
  return switch (protocol) {
    AiProtocol.openai => '$root$_openAiEndpoint',
    AiProtocol.anthropic => '$root$_anthropicEndpoint',
    AiProtocol.gemini => '$root/models/$m$_geminiEndpoint',
  };
}

/// 拉取模型列表的 URL（与聊天请求共用同一套基址归一）。
String modelsUrlFor(AiProtocol protocol, String baseUrl) {
  final String root =
      _versionRoot(protocol, normalizeBaseUrl(protocol, baseUrl));
  return '$root/models';
}
