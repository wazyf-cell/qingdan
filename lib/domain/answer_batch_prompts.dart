/// 批量作答的提示词与解析（纯函数，可单测）。
///
/// 为什么值得批量：一次模型往返里，**固定开销**（建连、系统提示、排队）占大头，
/// 十道题一起问比问十次省掉九次固定开销。代价是模型更容易漏题或串题，
/// 所以解析器按「题号 n」严格对齐，漏掉的那几题由调用方**逐题降级重问**，
/// 不影响已经解出来的题。
///
/// 与单题通道的契约一致：每一项仍然是
/// `{"n": 1, "answer": ..., "confidence": 0..1, "explanation": "..."}`。
library;

import 'dart:convert';

import 'answer_models.dart';
import 'answer_prompts.dart';

/// 一批最多几题。10 是经验值：再多，模型漏题的边际成本超过省下的往返。
const int kAnswerBatchSize = 10;

/// 批量题面的编号：1 基，与解析器里的 `n` 一一对应。
String buildBatchAnswerPrompt(List<QuestionSnapshot> qs) {
  final StringBuffer b = StringBuffer();
  b.writeln('下面有 ${qs.length} 道题，请逐题作答。');
  b.writeln('只输出一个 JSON 数组，不要输出任何解释文字、不要包代码块。');
  b.writeln('数组每一项形如 '
      '{"n": 1, "answer": "B", "confidence": 0.9, "explanation": "一句话依据"}；'
      'n 是题号（从 1 开始），必须覆盖下面每一道题，**不许漏题、不许改题号**。');
  b.writeln();
  for (int i = 0; i < qs.length; i++) {
    final QuestionSnapshot q = qs[i];
    b.writeln('【${i + 1}】');
    b.writeln('题型：${q.type.label}');
    b.writeln('题干：${q.stem}');
    if (q.type == AnswerQuestionType.judge && q.options.isNotEmpty) {
      // 判断题只报「对/错」：页面的 data 是 true/false，给模型看字母会诱导它答错。
      final String yes = q.options.first.text;
      final String no = q.options.length > 1 ? q.options[1].text : '错';
      b.writeln('选项：$yes / $no');
      b.writeln('answer 写成 "对" 或 "错"。');
    } else if (q.options.isNotEmpty) {
      b.writeln('选项：');
      for (final AnswerOption o in q.options) {
        b.writeln('  ${o.letter}. ${o.text}');
      }
      b.writeln(q.type == AnswerQuestionType.multiple
          ? 'answer 写成 ["A","C"] 这样的数组。'
          : 'answer 写成 "B" 这样的单个字母。');
    } else {
      b.writeln(q.type == AnswerQuestionType.blank
          ? 'answer 写成 ["第一空","第二空"] 这样的数组。'
          : '若为选择题请返回选项字母；若为填空题请返回按空序的答案数组。');
    }
    b.writeln();
  }
  return b.toString();
}

/// 解析批量回复。
///
/// 返回与 [qs] 等长的表：解出来的位置是答案，`null` 表示「这一题模型没给
/// 或给坏了」，交给调用方逐题重问——**不在这里伪造失败**，否则调用方
/// 分不清「模型不会」和「模型漏了」。
List<QuestionAnswer?> parseBatchAnswers(
    List<QuestionSnapshot> qs, String raw) {
  final List<QuestionAnswer?> out =
      List<QuestionAnswer?>.filled(qs.length, null);
  for (final Object? e in _extractArray(raw) ?? const <Object?>[]) {
    if (e is! Map) continue;
    final Map<String, Object?> item = e.cast<String, Object?>();
    final Object? n = item['n'] ?? item['index'] ?? item['id'];
    final int? pos = n is num ? n.toInt() : int.tryParse('${n ?? ''}');
    if (pos == null || pos < 1 || pos > qs.length) continue;
    if (out[pos - 1] != null) continue;
    // 复用单题解析：字母映射、判断题归一、填空分空都在那边，不重复实现。
    final QuestionAnswer a = parseAnswer(qs[pos - 1], jsonEncode(item));
    if (!a.isFailure) out[pos - 1] = a;
  }
  return out;
}

// ---------------------------------------------------------------------------
// 解析细节
// ---------------------------------------------------------------------------

/// 去掉 ``` 围栏，找到第一个配平的 JSON 数组。
List<Object?>? _extractArray(String raw) {
  String s = raw.trim();
  final int fence = s.indexOf('```');
  if (fence >= 0) {
    s = s.substring(fence + 3);
    if (s.startsWith('json')) s = s.substring(4);
    final int close = s.indexOf('```');
    if (close >= 0) s = s.substring(0, close);
  }
  final int start = s.indexOf('[');
  if (start < 0) return null;
  int depth = 0;
  for (int i = start; i < s.length; i++) {
    final String c = s[i];
    if (c == '[') depth++;
    if (c == ']') {
      depth--;
      if (depth == 0) {
        try {
          final Object? decoded = jsonDecode(s.substring(start, i + 1));
          return decoded is List ? decoded : null;
        } on FormatException {
          return null;
        }
      }
    }
  }
  return null;
}
