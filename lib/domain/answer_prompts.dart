/// AI 答题的提示词构造与模型回复解析（纯函数，可单测）。
///
/// 模型只被要求返回一个 JSON：`{"answer": ..., "confidence": 0..1, "explanation": ...}`。
/// 解析器要容忍三种常见偏差：包了 ``` 代码块、外面带解释文字、大小写/中文标点混用。
library;

import 'dart:convert';

import 'answer_models.dart';

/// 系统提示词：客观题按教科书定义作答，抠限定词，多选逐项判真伪。
const String kAnswerSystemPrompt = '你是一名严谨的大学课程助教。'
    '只回答题目本身，不寒暄、不解释无关内容。'
    '客观题按教科书定义作答，注意题目里的限定词（最坏情况、必须、只能等）。'
    '多选题逐项判断真伪，警惕绝对化表述。'
    '你的最终输出必须是一个 JSON 对象，形如 '
    '{"answer": ..., "confidence": 0.0~1.0, "explanation": "一句话依据"}，'
    '不要输出 JSON 以外的任何文字。';

/// 单题的用户提示词。
String buildAnswerPrompt(QuestionSnapshot q) {
  final StringBuffer b = StringBuffer();
  b.writeln('题型：${q.type.label}');
  b.writeln('题干：${q.stem}');
  if (q.type == AnswerQuestionType.judge && q.options.isNotEmpty) {
    // 判断题的选项字母是页面内部值（true/false），给模型看只会诱导它答错，
    // 只报「对/错」两个可选值。
    final String yes = q.options.first.text;
    final String no = q.options.length > 1 ? q.options[1].text : '错';
    b.writeln('选项：$yes / $no');
  } else if (q.options.isNotEmpty) {
    b.writeln('选项：');
    for (final AnswerOption o in q.options) {
      // 只给字母与文本；字母是服务端原始字母，模型按它作答。
      b.writeln('  ${o.letter}. ${o.text}');
    }
  }
  switch (q.type) {
    case AnswerQuestionType.single:
      b.writeln('请返回一个选项字母，answer 写成 "B" 这样的字符串。');
    case AnswerQuestionType.judge:
      // 判断题页面的选项 data 是 true/false，不是 A/B：让模型直接回「对/错」，
      // 再由解析器归一，避免模型回 "A" 而页面找不到同名字母（真机实测过的坑）。
      b.writeln('这是判断题，answer 直接写成 "对" 或 "错"，不要写选项字母。');
    case AnswerQuestionType.multiple:
      b.writeln('请返回全部正确选项字母，answer 写成 ["A","C"] 这样的数组。');
    case AnswerQuestionType.blank:
      if (q.subjective) {
        // 简答 / 论述与填空共用「写进文本框」的通道，但要求完全不同：填空要按空序
        // 给短词，简答要成段正文。让模型按填空题作答，它会只吐一个词。
        b.writeln('这是主观题（简答 / 论述一类），answer 写成一段完整、可直接'
            '粘贴的中文作答正文，不要写成数组、不要只给关键词、不要带题号。');
      } else {
        b.writeln('请按空序返回填空题答案，answer 写成 ["第一空","第二空"] 这样的数组。');
      }
    case AnswerQuestionType.unknown:
      b.writeln('若为选择题请返回选项字母；若为填空题请返回按空序的答案数组。');
  }
  return b.toString();
}

/// 从模型回复里解析出作答结果。解析失败时返回带 [QuestionAnswer.error] 的结果，
/// **不抛异常**——调用方据此记「失败」，其余题不受影响。
QuestionAnswer parseAnswer(QuestionSnapshot q, String raw) {
  final Map<String, Object?>? json = _extractJson(raw);
  if (json == null) {
    return QuestionAnswer.failure(q.index, q.qid, '模型回复不是 JSON');
  }
  final Object? ans = json['answer'];
  if (ans == null) {
    return QuestionAnswer.failure(q.index, q.qid, '模型回复缺少 answer');
  }
  final double confidence =
      (json['confidence'] as num?)?.toDouble().clamp(0, 1) ?? 0.5;
  final String explanation = (json['explanation'] as String?)?.trim() ?? '';

  if (q.type == AnswerQuestionType.blank) {
    final List<String> blanks = _blanksOf(ans);
    if (blanks.isEmpty) {
      return QuestionAnswer.failure(q.index, q.qid, '填空题答案为空');
    }
    return QuestionAnswer(
      index: q.index,
      qid: q.qid,
      letters: const <String>[],
      blanks: blanks,
      confidence: confidence,
      explanation: explanation,
    );
  }

  final List<String> letters = _lettersOf(ans, q);
  if (letters.isEmpty) {
    return QuestionAnswer.failure(q.index, q.qid, '选项字母为空');
  }
  return QuestionAnswer(
    index: q.index,
    qid: q.qid,
    letters: letters,
    blanks: const <String>[],
    confidence: confidence,
    explanation: explanation,
  );
}

// ---------------------------------------------------------------------------
// 解析细节
// ---------------------------------------------------------------------------

/// 去掉 ``` 围栏、找到第一个配平的 JSON 对象。
Map<String, Object?>? _extractJson(String raw) {
  String s = raw.trim();
  final int fence = s.indexOf('```');
  if (fence >= 0) {
    s = s.substring(fence + 3);
    if (s.startsWith('json')) s = s.substring(4);
    final int close = s.indexOf('```');
    if (close >= 0) s = s.substring(0, close);
  }
  final int start = s.indexOf('{');
  if (start < 0) return null;
  int depth = 0;
  for (int i = start; i < s.length; i++) {
    final String c = s[i];
    if (c == '{') depth++;
    if (c == '}') {
      depth--;
      if (depth == 0) {
        try {
          final Object? decoded = jsonDecode(s.substring(start, i + 1));
          return decoded is Map ? decoded.cast<String, Object?>() : null;
        } on FormatException {
          return null;
        }
      }
    }
  }
  return null;
}

/// `"B"` / `["A","C"]` / `"A,C"` / `"AC"` → 字母列表，并映射到选项的原始字母。
List<String> _lettersOf(Object? ans, QuestionSnapshot q) {
  final List<String> tokens = <String>[];
  if (ans is String) {
    final String s = ans.trim();
    if (q.type == AnswerQuestionType.multiple) {
      // 多选：先按分隔符拆，拆不开再逐字符拆（"AC"）。
      final List<String> split =
          s.split(RegExp(r'[,，、;；\s]+')).where((String e) => e.isNotEmpty).toList();
      if (split.length > 1) {
        tokens.addAll(split);
      } else {
        tokens.addAll(s.split(''));
      }
    } else {
      tokens.add(s);
    }
  } else if (ans is List) {
    for (final Object? e in ans) {
      if (e == null) continue;
      // 模型偶尔回 `[{"letter":"C","text":"丙"}]`：字母与文本都留着，
      // 交给 [_resolveToken] 按文本比对（两者冲突时文本赢）。
      if (e is Map) {
        final Object? letter = e['letter'] ?? e['answer'] ?? e['value'];
        final Object? text = e['text'] ?? e['option'];
        if (letter != null && text != null) {
          tokens.add('$letter. $text');
        } else if (letter != null || text != null) {
          tokens.add((letter ?? text).toString().trim());
        }
        continue;
      }
      tokens.add(e.toString().trim());
    }
  }
  final List<String> out = <String>[];
  for (final String t in tokens) {
    if (t.isEmpty) continue;
    final String mapped = _resolveToken(t, q);
    if (mapped.isEmpty || out.contains(mapped)) continue;
    out.add(mapped);
  }
  return out;
}

/// 一个 token 落成页面字母。带文本的 token（`"A. 甲的描述"`）**按文本判**。
///
/// 模型的字母和文本有时对不上：题干选项在页面上被打乱过（`orichoice` 才是真字母，
/// 显示出来的只是渲染产物），模型照着自己看到的顺序回 "A"，文本却明确指着另一个选项。
/// 这时文本是它真正在指的东西，字母只是它抄错了一位——所以文本优先，
/// 文本对不上任何选项时才退回按字母映射。题库返回的「A」同样走这条路。
String _resolveToken(String token, QuestionSnapshot q) {
  final RegExpMatch? m = RegExp(
    r'^\s*([A-Za-z0-9]{1,3})\s*[.、．:：)）]+\s*(\S.*)$',
  ).firstMatch(token);
  if (m != null) {
    final String text = m.group(2)!.trim();
    final String byText = _letterByText(text, q);
    if (byText.isNotEmpty) return byText;
    return _mapToken(m.group(1)!, q);
  }
  return _mapToken(token, q);
}

/// 按选项文本找字母：先做整串比较；再试「一方包含另一方」，
/// 但要求短的那侧至少两个字，免得「对」这种单字把判断题/短选项全带跑。
String _letterByText(String text, QuestionSnapshot q) {
  final String want = _normalize(text);
  if (want.isEmpty) return '';
  for (final AnswerOption o in q.options) {
    if (_normalize(o.text) == want) return o.letter;
  }
  if (want.length < 2) return '';
  for (final AnswerOption o in q.options) {
    final String have = _normalize(o.text);
    if (have.length < 2) continue;
    if (have.contains(want) || want.contains(have)) return o.letter;
  }
  return '';
}

/// 把模型的 token 映射成页面用来提交的字母：
/// 先按选项字母匹配（不分大小写），再按选项文本匹配，判断题按对错词归一。
String _mapToken(String token, QuestionSnapshot q) {
  final String t = token.trim();
  // 判断题：对/错、正确/错误、true/false、T/F、√/×；模型若仍回 A/B 或 1/2，
  // 按选项位置归一（第 1 个 = 对，第 2 个 = 错）——页面 `data` 常是 true/false，
  // 回 "A" 在页面上找不到同名字母，实测会变成「点击 0 次」的填写失败。
  if (q.type == AnswerQuestionType.judge) {
    final String norm = t.toLowerCase();
    if (<String>['对', '正确', 'true', 't', '√', 'yes', 'y'].contains(norm)) {
      return _judgeLetter(q, 'true');
    }
    if (<String>['错', '错误', 'false', 'f', '×', 'x', 'no', 'n'].contains(norm)) {
      return _judgeLetter(q, 'false');
    }
    final int? pos = _positionalIndex(norm);
    if (pos != null && q.options.length >= 2) {
      return _judgeLetter(q, pos == 0 ? 'true' : 'false');
    }
  }
  // 字母匹配（大小写无关）。
  for (final AnswerOption o in q.options) {
    if (o.letter.toLowerCase() == t.toLowerCase()) return o.letter;
  }
  // 文本匹配（去掉空白与标点后再比）。
  final String normToken = _normalize(t);
  for (final AnswerOption o in q.options) {
    if (_normalize(o.text) == normToken) return o.letter;
  }
  // 兜底：单个字母原样返回（可能是页面外字母，提交时会被忽略）。
  if (t.length == 1 && RegExp('[A-Za-z]').hasMatch(t)) return t.toUpperCase();
  return '';
}

String _judgeLetter(QuestionSnapshot q, String want) {
  for (final AnswerOption o in q.options) {
    if (o.letter == want) return o.letter;
  }
  // 没找到 data=true/false 的选项时，退回第一个/第二个选项字母。
  if (q.options.isEmpty) return want;
  return want == 'true' ? q.options.first.letter : q.options.last.letter;
}

/// 模型把判断题答成位置（"A"/"B"、"1"/"2"）时换算成 0/1 下标；否则 null。
int? _positionalIndex(String token) {
  const Map<String, int> byLetter = <String, int>{'a': 0, 'b': 1};
  const Map<String, int> byDigit = <String, int>{'1': 0, '2': 1};
  if (token.length != 1) return null;
  return byLetter[token] ?? byDigit[token];
}

String _normalize(String s) =>
    s.replaceAll(RegExp(r'[\s\p{P}]', unicode: true), '').toLowerCase();

List<String> _blanksOf(Object? ans) {
  if (ans is String) {
    final String s = ans.trim();
    if (s.isEmpty) return const <String>[];
    if (s.contains('#')) {
      return s.split('#').map((String e) => e.trim()).toList();
    }
    return <String>[s];
  }
  if (ans is List) {
    return ans
        .where((Object? e) => e != null)
        .map((Object? e) => e.toString().trim())
        .where((String e) => e.isNotEmpty)
        .toList();
  }
  return const <String>[];
}
