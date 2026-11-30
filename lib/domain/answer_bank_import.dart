/// `answererWrapper` JSON → 题库配置：只取能静态表达的部分，handler 一律降级。
///
/// ocsjs 的配置里 `data.xxx.handler` 与顶层 `handler` 都是要 eval 的 JS。
/// 应用不执行用户脚本，所以：
/// - 请求体里带 handler 的字段按占位符还原（`${title}` / `${options}` / `${type}`）；
/// - 响应 handler 忽略，改用字段路径（默认 `data` + `question/answer/explanation`）。
/// 导出的 [BankImport.warning] 会把这两点告诉用户，不静默。
library;

import 'dart:convert';

import 'answer_bank.dart';

class BankImport {
  const BankImport({required this.profile, this.token = '', this.warning = ''});

  final AnswerBankProfile profile;

  /// 从 `headers` 里摘出的令牌（Authorization / token），存系统凭据库。
  final String token;

  /// 空串 = 没有需要提醒的降级。
  final String warning;
}

/// 解析一段 answererWrapper JSON；不是 JSON 对象时抛 [FormatException]。
BankImport importAnswererWrapper(String raw, AnswerBankProfile base) {
  final Object? decoded = jsonDecode(raw);
  // ocsjs 的「题库配置」在生态里两种写法都有：单对象，和一个只放一份配置的数组
  // （ZError 的官方示例就是数组）。数组里多份时取第一份，并在提示里说清。
  final List<String> notes = <String>[];
  Map<String, Object?> json;
  if (decoded is Map) {
    json = decoded.cast<String, Object?>();
  } else if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
    json = (decoded.first as Map).cast<String, Object?>();
    if (decoded.length > 1) {
      notes.add('配置数组里有 ${decoded.length} 份，只导入了第一份');
    }
  } else {
    throw const FormatException('不是一个 JSON 对象');
  }

  String token = '';
  String authHeader = base.authHeader;
  final Object? headers = json['headers'];
  if (headers is Map) {
    for (final MapEntry<Object?, Object?> e in headers.entries) {
      final String name = e.key.toString();
      final String value = e.value.toString();
      if (value.trim().isEmpty) continue;
      final String lower = name.toLowerCase();
      if (lower == 'authorization' || lower == 'token' || lower == 'cookie') {
        authHeader = name;
        token = value;
      }
    }
  }

  String bodyTemplate = base.bodyTemplate;
  final Object? data = json['data'];
  if (data is Map) {
    final Map<String, Object?> rendered = <String, Object?>{};
    for (final MapEntry<Object?, Object?> e in data.entries) {
      final String key = e.key.toString();
      final Object? value = e.value;
      if (value is String) {
        rendered[key] = value;
      } else if (value is Map && value['handler'] is String) {
        final String placeholder = _placeholderFor(key);
        if (placeholder.isEmpty) {
          // 认不出的 handler 字段（图片数组、建议题干这类）直接不发：
          // 发一个空串过去，服务端会按错误类型拒绝整次查询。
          notes.add('请求体字段 `$key` 无法静态表达，已略过');
        } else {
          rendered[key] = placeholder;
          notes.add('请求体字段 `$key` 的 handler 已换成占位符');
        }
      }
    }
    if (rendered.isNotEmpty) {
      bodyTemplate = jsonEncode(rendered);
    }
  }
  if (json['handler'] is String) {
    notes.add('响应 handler 不执行，已按标准契约用字段路径解析');
  }

  return BankImport(
    profile: base.copyWith(
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? json['name'] as String
          : base.name,
      url: (json['url'] as String?)?.trim().isNotEmpty == true
          ? (json['url'] as String).trim()
          : base.url,
      method: ((json['method'] as String?) ?? base.method).toUpperCase(),
      bodyTemplate: bodyTemplate,
      authHeader: authHeader,
    ),
    token: token,
    warning: notes.join('；'),
  );
}

String _placeholderFor(String key) => switch (key.toLowerCase()) {
      'question' || 'title' || 'stem' => r'${title}',
      'options' || 'option' => r'${options}',
      'type' || 'typename' => r'${type}',
      _ => '',
    };
