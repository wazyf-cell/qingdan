/// 题库配置模型与请求渲染：ocsjs `answererWrapper` 契约里「发出去的那一半」。
///
/// 参考来源：`相关来源或素材/ocsjs-5.0.zip` →
/// `packages/core/src/core/answer-wrapper/interface.ts`（`AnswererWrapper`）；
/// 请求体占位符照抄其 `answer.wrapper.handler.ts` 的 `${title} / ${options} / ${type}`。
library;

import 'dart:convert';

import 'answer_models.dart';

/// 默认请求体模板：`${title}` / `${options}` / `${type}` 是替换位。
const String kDefaultBankBody =
    r'{"question": "${title}", "options": "${options}", "type": "${type}"}';

/// 表单型题库（ICodeF 这类老接口）的默认请求体。
const String kDefaultBankFormBody = r'question=${question}&type=${type}';

/// 一份题库配置。令牌不在这里——只存凭据库键名引用（与 AI 配置同一铁律）。
class AnswerBankProfile {
  const AnswerBankProfile({
    required this.id,
    required this.name,
    required this.url,
    this.method = 'POST',
    this.bodyTemplate = kDefaultBankBody,
    this.authHeader = 'Authorization',
    this.dataPath = 'data',
    this.questionField = 'question',
    this.answerField = 'answer',
    this.explanationField = 'explanation',
    this.enabled = true,
    this.order = 0,
    this.contentType = 'json',
    this.extraHeaders = const <String, String>{},
  });

  final String id;
  final String name;
  final String url;

  /// `POST` 或 `GET`。GET 时请求体不带，题干走 URL 占位符（见 [renderBankUrl]）。
  final String method;
  final String bodyTemplate;

  /// 令牌注入的请求头名；留空 = 不带令牌。
  final String authHeader;

  /// 响应里「命中列表」的路径，支持 `data` / `data.list` / `data[0]`。
  final String dataPath;
  final String questionField;
  final String answerField;
  final String explanationField;
  final bool enabled;

  /// 查询顺序：小的先查；相同则按列表顺序。10 个库时才需要它。
  final int order;

  /// `json`（默认）或 `form`：表单型题库的请求体与 Content-Type 不一样。
  final String contentType;

  /// 题库强制要求的额外请求头（万能的 `plat`、题库海的 `v`）。
  final Map<String, String> extraHeaders;

  /// 系统凭据库里本配置令牌的键名。
  String get tokenRef => 'answer.bank.$id.key';

  AnswerBankProfile copyWith({
    String? name,
    String? url,
    String? method,
    String? bodyTemplate,
    String? authHeader,
    String? dataPath,
    String? questionField,
    String? answerField,
    String? explanationField,
    bool? enabled,
    int? order,
    String? contentType,
    Map<String, String>? extraHeaders,
  }) =>
      AnswerBankProfile(
        id: id,
        name: name ?? this.name,
        url: url ?? this.url,
        method: method ?? this.method,
        bodyTemplate: bodyTemplate ?? this.bodyTemplate,
        authHeader: authHeader ?? this.authHeader,
        dataPath: dataPath ?? this.dataPath,
        questionField: questionField ?? this.questionField,
        answerField: answerField ?? this.answerField,
        explanationField: explanationField ?? this.explanationField,
        enabled: enabled ?? this.enabled,
        order: order ?? this.order,
        contentType: contentType ?? this.contentType,
        extraHeaders: extraHeaders ?? this.extraHeaders,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'url': url,
        'method': method,
        'bodyTemplate': bodyTemplate,
        'authHeader': authHeader,
        'dataPath': dataPath,
        'questionField': questionField,
        'answerField': answerField,
        'explanationField': explanationField,
        'enabled': enabled,
        'order': order,
        'contentType': contentType,
        'extraHeaders': extraHeaders,
      };

  static AnswerBankProfile fromJson(Map<String, Object?> json) =>
      AnswerBankProfile(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        url: (json['url'] as String?) ?? '',
        method: ((json['method'] as String?) ?? 'POST').toUpperCase(),
        bodyTemplate: (json['bodyTemplate'] as String?) ?? kDefaultBankBody,
        authHeader: (json['authHeader'] as String?) ?? 'Authorization',
        dataPath: (json['dataPath'] as String?) ?? 'data',
        questionField: (json['questionField'] as String?) ?? 'question',
        answerField: (json['answerField'] as String?) ?? 'answer',
        explanationField:
            (json['explanationField'] as String?) ?? 'explanation',
        enabled: (json['enabled'] as bool?) ?? true,
        // 老配置没有 order：缺省 0，排序退回「列表顺序」，行为不变。
        order: (json['order'] as num?)?.toInt() ?? 0,
        contentType: (json['contentType'] as String?) ?? 'json',
        extraHeaders: <String, String>{
          if (json['extraHeaders'] is Map)
            for (final MapEntry<Object?, Object?> e
                in (json['extraHeaders'] as Map).entries)
              '${e.key}': '${e.value}',
        },
      );
}

/// 题库里搜到的一条。
class BankHit {
  const BankHit(
      {required this.question, required this.answer, this.explanation = ''});

  final String question;
  final String answer;
  final String explanation;
}

/// 按模板渲染请求体。模板里的替换位没写也不会崩：解析不出 JSON 就退回最小体。
///
/// `${token}` 是给「令牌必须放在请求体里」的题库（言溪这类 `POST /query`
/// 校验 body.token 的服务）用的；放在请求头里的令牌仍走 authHeader 那条路。
/// `${question}` 是 `${title}` 的别名：tikuAdapter 的通用配置格式用这个写法。
Map<String, Object?> renderBankBody(AnswerBankProfile p, QuestionSnapshot q,
    {String token = ''}) {
  final String template =
      p.bodyTemplate.trim().isEmpty ? kDefaultBankBody : p.bodyTemplate;
  final String options =
      q.options.map((AnswerOption o) => '${o.letter}. ${o.text}').join('\n');
  // 替换值必须按 JSON 字符串转义：选项里本来就有换行，直接拼会把模板弄坏，
  // 于是整份 body 退化成只有题干——题库那边看不到选项，匹配率直接掉。
  final String rendered = template
      .replaceAll(r'${title}', _jsonEscape(q.stem))
      .replaceAll(r'${question}', _jsonEscape(q.stem))
      .replaceAll(r'${options}', _jsonEscape(options))
      .replaceAll(r'${type}', _jsonEscape(q.type.label))
      .replaceAll(r'${token}', _jsonEscape(token))
      // 认不出的占位符（ocsjs 生态里还有 ${suggestion_title}、${images} 之类）
      // 一律换成空串：原样发过去，服务端容易直接判请求非法。
      .replaceAllMapped(
          RegExp(r'\$\{[A-Za-z0-9_]+\}'), (Match _) => '');
  try {
    final Object? decoded = jsonDecode(rendered);
    if (decoded is Map) return decoded.cast<String, Object?>();
  } on FormatException {
    // 模板不是合法 JSON：退回最小请求体，让题库至少能按题干查。
  }
  return <String, Object?>{'question': q.stem, 'type': q.type.label};
}

/// 按模板渲染 GET 地址：GET 不带请求体（[IoAiTransport] 会跳过），
/// 所以题干、选项、令牌只能放进 URL 的占位符里。
///
/// 占位符与请求体同名，替换值做 URL 编码。没写占位符就原样返回。
String renderBankUrl(AnswerBankProfile p, QuestionSnapshot q,
    {String token = ''}) {
  final String options =
      q.options.map((AnswerOption o) => '${o.letter}. ${o.text}').join('\n');
  String esc(String raw) => Uri.encodeQueryComponent(raw);
  return p.url
      .replaceAll(r'${title}', esc(q.stem))
      .replaceAll(r'${question}', esc(q.stem))
      .replaceAll(r'${options}', esc(options))
      .replaceAll(r'${type}', esc(q.type.label))
      .replaceAll(r'${token}', esc(token))
      .replaceAllMapped(RegExp(r'\$\{[A-Za-z0-9_]+\}'), (Match _) => '');
}

/// 按模板渲染表单请求体（`application/x-www-form-urlencoded`）。
///
/// 表单型题库（ICodeF 的 `cx.icodef.com/wyn-nb`）只读 `question=`，发 JSON
/// 会被判非法请求。替换值做 URL 编码；`&` 分隔符由模板自己写。
String renderBankFormBody(AnswerBankProfile p, QuestionSnapshot q,
    {String token = ''}) {
  final String template =
      p.bodyTemplate.trim().isEmpty ? kDefaultBankFormBody : p.bodyTemplate;
  String esc(String raw) => Uri.encodeQueryComponent(raw);
  final String options =
      q.options.map((AnswerOption o) => '${o.letter}. ${o.text}').join('\n');
  return template
      .replaceAll(r'${title}', esc(q.stem))
      .replaceAll(r'${question}', esc(q.stem))
      .replaceAll(r'${options}', esc(options))
      .replaceAll(r'${type}', esc(q.type.label))
      .replaceAll(r'${token}', esc(token))
      .replaceAllMapped(RegExp(r'\$\{[A-Za-z0-9_]+\}'), (Match _) => '');
}

/// JSON 字符串转义：借 jsonEncode 的正经实现，别手写转义表。
String _jsonEscape(String raw) {
  final String quoted = jsonEncode(raw);
  return quoted.substring(1, quoted.length - 1);
}