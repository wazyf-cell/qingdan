/// 题库响应解析：路径取值、命中归一、错误文案。
///
/// 覆盖四种真实形态（都来自 tikuAdapter 的适配器源码）：
/// - 对象数组 `[{question, answer, explanation}]`（标准契约）
/// - 二元组数组 `[[题干, 答案]]`（ocsjs 归一后的形态）
/// - 纯字符串 `{"data": "A#B"}`（icodef / enncy / lemon）
/// - 候选列表 `[["甲","乙"], ["A甲","B乙"]]`（tikuAdapter 的 `answer.allAnswer`）
library;

import 'answer_bank_model.dart';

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

/// 题库响应 → 命中列表。
List<BankHit> parseBankHits(Object? json, AnswerBankProfile p) {
  final Object? node = digPath(json, p.dataPath);
  final List<BankHit> out = <BankHit>[];

  void add(String question, String answer, [String explanation = '']) {
    final String text = answer.trim();
    if (text.isEmpty || looksLikeBankError(text)) return;
    out.add(BankHit(
        question: question, answer: text, explanation: explanation));
  }

  void addMap(Object? entry) {
    if (entry is! Map) return;
    final Map<String, Object?> m = entry.cast<String, Object?>();
    add(
      _fieldText(m[p.questionField]),
      _fieldText(m[p.answerField]),
      _fieldText(m[p.explanationField]),
    );
  }

  // 1) 整个节点就是一个答案字符串（icodef / enncy / lemon 的 `data` 形态）。
  if (node is String) {
    add('', node);
    return out;
  }

  // 2) 字符串数组：一条答案被拆成多项（`["A","B"]`），拼回去当一条。
  if (node is List && node.isNotEmpty && node.every((Object? e) => e is String)) {
    add('', node.map((Object? e) => e as String).join('#'));
    return out;
  }

  // 3) 候选列表：每一项都是「同一条答案的另一种写法」。
  if (node is List &&
      node.isNotEmpty &&
      node.every(
          (Object? e) => e is List && e.every((Object? s) => s is String))) {
    for (final Object? raw in node) {
      final List<String> parts = (raw as List).cast<String>();
      // 两项、且第一项明显更长（≥4 字差距）→ 仍按 `[题干, 答案]` 二元组理解；
      // 其余按「多种写法」用 `#` 拼成一条，交给 answerFromBank 按题型归一。
      if (parts.length == 2 && parts[0].length >= parts[1].length + 4) {
        add(parts[0], parts[1]);
      } else {
        add('', parts.join('#'));
      }
    }
    return out;
  }

  // 4) 常规：对象数组、二元组数组，或单个对象。
  //
  // 二元组的题面/答案都可能是数组（`[["1+1=?","2"]]`、`[["题干",["A","B"]]]`、
  // 外面再套一层 `[[["题干","A"]]]`）：统一走 `_fieldText` 递归拍平，
  // 以前 `.toString()` 会把数组写成字面量「[A, B]」填进卷子。
  void addEntry(Object? entry) {
    if (entry is Map) {
      addMap(entry);
      return;
    }
    if (entry is List) {
      if (entry.isEmpty) return;
      // 只有一项时按「多套了一层」处理，继续往里走。
      if (entry.length == 1) {
        addEntry(entry.first);
        return;
      }
      add(
        _fieldText(entry[0]),
        _fieldText(entry[1]),
        entry.length >= 3 ? _fieldText(entry[2]) : '',
      );
      return;
    }
    addMap(entry);
  }

  if (node is List) {
    for (final Object? e in node) {
      addEntry(e);
    }
    return out;
  }
  addEntry(node);
  return out;
}

/// 字段值归一：字符串原样，数组（爱点 `qlist[].answer`、题库海
/// `data.answer`）按 `#` 拼成一条，其余类型转字符串。
String _fieldText(Object? raw) {
  if (raw == null) return '';
  // 递归拍平：`[["A","B"]]` 这种再套一层的答案以前会变成字面量「[A, B]」，
  // 校验时因为「不是错误词、长度也够」被放行，最后整串填进答题框。
  if (raw is List) {
    final List<String> parts = <String>[];
    for (final Object? e in raw) {
      final String text = _fieldText(e);
      if (text.isNotEmpty) parts.add(text);
    }
    return parts.join('#');
  }
  // 对象类型不可能是答案文本，转字符串只会得到「{...}」。
  if (raw is Map) return '';
  return raw.toString().trim();
}

/// 响应里「说明为什么没答案」的那句话（凭证为空、次数已用完…）；没有就返回空串。
///
/// 只用来把失败原因说给用户听：这些文案仍会被 [parseBankHits] 滤掉，不会填进卷子。
String bankErrorText(Object? json, AnswerBankProfile p) {
  final Object? node = digPath(json, p.dataPath);
  String pick(Object? entry) {
    if (entry is Map) {
      final Map<String, Object?> m = entry.cast<String, Object?>();
      final String answer = _fieldText(m[p.answerField]).trim();
      if (answer.isNotEmpty && looksLikeBankError(answer)) return answer;
    } else if (entry is List && entry.length >= 2) {
      final String answer = entry[1].toString().trim();
      if (answer.isNotEmpty && looksLikeBankError(answer)) return answer;
    } else if (entry is String) {
      final String answer = entry.trim();
      if (answer.isNotEmpty && looksLikeBankError(answer)) return answer;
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
  // 也有题库把失败原因放在 msg / message 里（Wan：code=0 时只给 msg；
  // ZError 把 msg 放在 dataPath 指到的那层里面：`{success:false,data:{...,msg}}`）。
  // 先看数据结构内部，再看根对象；这不是答案字段，按状态消息处理，
  // 成功类的文案不拿来说事。
  String statusOf(Object? obj) {
    if (obj is! Map) return '';
    for (final String key in <String>['msg', 'message', 'error']) {
      final Object? value = obj[key];
      if (value is! String) continue;
      final String text = value.trim();
      if (text.isEmpty || looksLikeOk(text)) continue;
      return text;
    }
    return '';
  }

  final String fromData = statusOf(node);
  if (fromData.isNotEmpty) return fromData;
  return statusOf(json);
}

/// 「查询成功」这类没有信息量的状态词，不当成失败原因显示。
bool looksLikeOk(String text) {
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
///
/// M7.5 补的那批（`未连接` / `获取配置` / `请前往` …）来自真机截图：
/// 「当前题库未连接，请前往 --- 获取配置」整句被填进了简答题的 UEditor。
/// 这张表只管「明显是提示语」的短词，题型级判断在
/// `answer_bank_validate.dart` 的 `checkBankAnswer`。
///
/// 刻意**不收** `token` / `http://` / `https://`：这三样在计算机课的正常填空答案里
/// 完全可能出现（「JWT 的三段是 header / payload / signature」「网址以 https:// 开头」），
/// 放进全局过滤会误杀真答案。它们只在客观题校验里当「不可能是选项字母」的旁证。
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
  // 「暂无答案 / 暂无解析」是题库没收录时最常见的两种回话；旧表里没有它们，
  // 填空题会把整句提示写进答题框（`checkBankAnswer` 的 blank 分支只靠这张表兜底）。
  '暂无答案',
  '暂无解析',
  '请联系客服',
  '未连接',
  '获取配置',
  '请前往',
  '请先',
  '接口异常',
  '服务器错误',
  '扫码',
  '令牌',
];

bool looksLikeBankError(String answer) {
  for (final String hint in kBankErrorHints) {
    if (answer.contains(hint)) return true;
  }
  return false;
}