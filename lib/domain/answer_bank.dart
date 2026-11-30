/// 题库（脚本源）的模型与解析：ocsjs `answererWrapper` 契约的可用子集。
///
/// 为什么不复刻 ocsjs 的 `handler` / `data.xxx.handler` 脚本：那是要 eval 的
/// 任意 JS，本应用既不带 JS 引擎，也不该为用户粘贴的脚本开口子。标准契约
/// （`POST /search` → `{code:0,data:[{question,answer,explanation}]}`）开箱可用；
/// 字段名与数据路径都可改，非标准题库改字段即可，不必改代码。
library;

import 'dart:convert';

import 'answer_models.dart';
import 'answer_prompts.dart';

/// 默认请求体模板：`${title}` / `${options}` / `${type}` 是替换位。
const String kDefaultBankBody =
    r'{"question": "${title}", "options": "${options}", "type": "${type}"}';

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
  });

  final String id;
  final String name;
  final String url;

  /// `POST` 或 `GET`（GET 时请求体不带，题干走查询串由模板自行拼进 url）。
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
      };

  static AnswerBankProfile fromJson(Map<String, Object?> json) =>
      AnswerBankProfile(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        url: (json['url'] as String?) ?? '',
        method: ((json['method'] as String?) ?? 'POST').toUpperCase(),
        bodyTemplate:
            (json['bodyTemplate'] as String?) ?? kDefaultBankBody,
        authHeader: (json['authHeader'] as String?) ?? 'Authorization',
        dataPath: (json['dataPath'] as String?) ?? 'data',
        questionField: (json['questionField'] as String?) ?? 'question',
        answerField: (json['answerField'] as String?) ?? 'answer',
        explanationField:
            (json['explanationField'] as String?) ?? 'explanation',
        enabled: (json['enabled'] as bool?) ?? true,
      );
}

/// 题库里搜到的一条。
class BankHit {
  const BankHit({required this.question, required this.answer,
      this.explanation = ''});

  final String question;
  final String answer;
  final String explanation;
}

/// 按模板渲染请求体。模板里的替换位没写也不会崩：解析不出 JSON 就退回最小体。
///
/// `${token}` 是给「令牌必须放在请求体里」的题库（言溪这类 `POST /query`
/// 校验 body.token 的服务）用的；放在请求头里的令牌仍走 authHeader 那条路。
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

/// JSON 字符串转义：借 jsonEncode 的正经实现，别手写转义表。
String _jsonEscape(String raw) {
  final String quoted = jsonEncode(raw);
  return quoted.substring(1, quoted.length - 1);
}

/// 题库响应 → 命中列表。`data` 里既支持对象数组，也支持 `[题干, 答案]` 二元组
/// （ocsjs 的 handler 归一后的形态）。
List<BankHit> parseBankHits(Object? json, AnswerBankProfile p) {
  final Object? node = digPath(json, p.dataPath);
  final List<BankHit> out = <BankHit>[];
  void addHit(Object? entry) {
    if (entry is Map) {
      final Map<String, Object?> m = entry.cast<String, Object?>();
      final String answer = (m[p.answerField] ?? '').toString().trim();
      if (answer.isEmpty || _looksLikeBankError(answer)) return;
      out.add(BankHit(
        question: (m[p.questionField] ?? '').toString(),
        answer: answer,
        explanation: (m[p.explanationField] ?? '').toString(),
      ));
    } else if (entry is List && entry.length >= 2) {
      final String answer = entry[1].toString().trim();
      if (answer.isEmpty || _looksLikeBankError(answer)) return;
      out.add(BankHit(question: entry[0].toString(), answer: answer));
    }
  }

  if (node is List) {
    for (final Object? e in node) {
      addHit(e);
    }
  } else {
    addHit(node);
  }
  return out;
}

/// 响应里「说明为什么没答案」的那句话（凭证为空、次数已用完…）；没有就返回空串。
///
/// 只用来把失败原因说给用户听：这些文案仍会被 [parseBankHits] 滤掉，不会填进卷子。
String bankErrorText(Object? json, AnswerBankProfile p) {
  final Object? node = digPath(json, p.dataPath);
  String pick(Object? entry) {
    if (entry is Map) {
      final Map<String, Object?> m = entry.cast<String, Object?>();
      final String answer = (m[p.answerField] ?? '').toString().trim();
      if (answer.isNotEmpty && _looksLikeBankError(answer)) return answer;
    } else if (entry is List && entry.length >= 2) {
      final String answer = entry[1].toString().trim();
      if (answer.isNotEmpty && _looksLikeBankError(answer)) return answer;
    }
    return '';
  }

  if (node is List) {
    for (final Object? e in node) {
      final String text = pick(e);
      if (text.isNotEmpty) return text;
    }
    return '';
  }
  final String fromNode = pick(node);
  if (fromNode.isNotEmpty) return fromNode;
  // 也有题库把失败原因放在根对象的 msg / message 里（Wan：code=0 时只给 msg）。
  // 这不是答案字段，按状态消息处理；成功类的文案不拿来说事。
  if (json is Map) {
    for (final String key in <String>['msg', 'message', 'error']) {
      final Object? value = json[key];
      if (value is! String) continue;
      final String text = value.trim();
      if (text.isEmpty || _looksLikeOk(text)) continue;
      return text;
    }
  }
  return '';
}

/// 「查询成功」这类没有信息量的状态词，不当成失败原因显示。
bool _looksLikeOk(String text) {
  const List<String> ok = <String>['成功', 'ok', 'success', '查询完成'];
  final String lower = text.toLowerCase();
  for (final String word in ok) {
    if (lower == word || lower == '$word！' || lower == '$word!') return true;
  }
  return false;
}

/// 题库把「令牌无效 / 次数用完」这类提示写进答案字段时，别把它当成答案填进卷子。
///
/// 这些词条都是几家题库真实的错误文案（言溪：「凭证为空」「题库配置已经无效」；
/// 常见：「次数已用完」「未找到答案」）。宁可这一题回落 AI，也不能填一句错误提示
/// 到答题框里。
const List<String> kBankErrorHints = <String>[
  '凭证为空',
  '配置错误',
  '已经无效',
  '配置过期',
  '请登录题库',
  '次数已用',
  '次数不足',
  '未找到答案',
  '没有找到答案',
  '请联系客服',
];

bool _looksLikeBankError(String answer) {
  for (final String hint in kBankErrorHints) {
    if (answer.contains(hint)) return true;
  }
  return false;
}

/// 按 `a.b[0].c` 这类路径取节点；取不到返回 null。
Object? digPath(Object? node, String path) {
  // `.`（或空串）= 答案就在最外层，不往子节点走。Wan 这类题库是这种形态。
  final String trimmed = path.trim();
  if (trimmed.isEmpty || trimmed == '.') return node;
  Object? cur = node;
  for (final String seg in trimmed.split('.')) {
    if (seg.isEmpty) continue;
    final RegExpMatch? m =
        RegExp(r'^([^\[\]]*)(?:\[(\d+)\])?$').firstMatch(seg);
    if (m == null) return null;
    final String key = m.group(1) ?? '';
    if (key.isNotEmpty) {
      if (cur is! Map) return null;
      cur = cur[key];
    }
    final String? index = m.group(2);
    if (index != null) {
      final int at = int.parse(index);
      if (cur is! List || at >= cur.length) return null;
      cur = cur[at];
    }
  }
  return cur;
}

/// 题干归一：去序号、去「(单选题)」、去空白与标点，只留可比对的内容。
///
/// 题库站收录的题干常带自己的编号与题型标注，直接等值比较命中率会很低。
String normalizeBankStem(String raw) => raw
    .replaceAll(RegExp(r'^\s*\d+\s*[.、．)]\s*'), '')
    .replaceAll(RegExp(r'[（(][^）)]{0,6}题[）)]'), '')
    .replaceAll(RegExp(r'''[\s,.;:?!"'()\[\]{}<>/\\|`~@#$%^&*_+=\-—…·]'''), '')
    .replaceAll(RegExp(r'''[，。？！；：、“”‘’（）【】《》]'''), '')
    .toLowerCase();

/// Dice 系数（二字符组）：中文题干按字符切片比按词切更稳。
double stemSimilarity(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  if (a == b) return 1;
  final String s = a.length <= b.length ? a : b;
  final String l = a.length <= b.length ? b : a;
  if (l.contains(s) && s.length >= (l.length * 0.6)) return 0.92;
  final Set<String> x = _bigrams(a);
  final Set<String> y = _bigrams(b);
  if (x.isEmpty || y.isEmpty) return 0;
  int inter = 0;
  for (final String g in x) {
    if (y.contains(g)) inter++;
  }
  return 2 * inter / (x.length + y.length);
}

Set<String> _bigrams(String s) => s.length < 2
    ? <String>{s}
    : <String>{for (int i = 0; i + 2 <= s.length; i++) s.substring(i, i + 2)};

/// 在命中里挑题干最像的一条；低于 [threshold] 视为没搜到（宁缺毋滥，
/// 错答案比没有答案更坏）。
BankHit? pickBankHit(String stem, List<BankHit> hits,
    {double threshold = 0.62}) {
  final String want = normalizeBankStem(stem);
  BankHit? best;
  double bestScore = 0;
  for (final BankHit h in hits) {
    // 题库只回一条、且不带题干（ZError 这类 `{data:{code,data,msg}}` 形态）：
    // 服务端已经做过匹配，这里没有可比的题干，按满分信它——否则这类题库
    // 永远命中不了。错误文案在 parseBankHits 里已经滤掉。
    if (normalizeBankStem(h.question).isEmpty) return h;
    final double score = stemSimilarity(want, normalizeBankStem(h.question));
    if (score > bestScore) {
      bestScore = score;
      best = h;
    }
  }
  return bestScore >= threshold ? best : null;
}

/// 题库答案 → [QuestionAnswer]：复用 `parseAnswer` 的字母/多空/对错归一，
/// 只是把「模型回复」换成题库原文，置信度按命中给满。
QuestionAnswer answerFromBank(QuestionSnapshot q, BankHit hit) {
  final QuestionAnswer parsed = parseAnswer(
    q,
    jsonEncode(<String, Object?>{
      'answer': hit.answer,
      'confidence': 1,
      'explanation':
          hit.explanation.trim().isEmpty ? '来自题库' : hit.explanation.trim(),
    }),
  );
  return parsed.withSource(AnswerSourceKind.bank);
}
