/// 题库答案按题型硬校验（M7.5 Q4）。
///
/// 为什么要有这一层：题库把「当前题库未连接，请前往 xxx 获取配置」这类**错误文案**
/// 写进答案字段时，旧链路只按一张关键词表过滤（`kBankErrorHints`），表外的文案
/// 会被当成合法答案一路走完 `parseAnswer` → `_blanksOf` → 填进答题框，AI 连上场
/// 的机会都没有。真机上报的就是这个。
///
/// 现在的口径是「按题型判能不能是答案」：单选必须恰好一个选项字母、多选至少两个、
/// 判断必须能归一成对/错、填空主观必须是 1–200 字的正文。判不过一律当**未命中**，
/// 交给下一个库或 AI 兜底——宁可没答案，也不把一句提示语填进卷子。
library;

import 'answer_bank_parse.dart' show looksLikeBankError;
import 'answer_models.dart';

/// 校验结果。[reject] 非空 = 不采信；文案直接给用户看，不写进卷子。
class BankCheck {
  const BankCheck({
    this.letters = const <String>[],
    this.blanks = const <String>[],
    this.reject = '',
  });

  /// 单选 / 多选 / 判断归一后的页面字母。
  final List<String> letters;

  /// 填空 / 主观题的原文（按 `#` 拆好的多空）。
  final List<String> blanks;

  /// 非空 = 不采信，当未命中。
  final String reject;

  bool get ok => reject.isEmpty;
}

/// 客观题里绝不可能出现的答案标记。
///
/// 只对单选/多选/判断生效：填空题的合法答案**就是** `token` 这种词，对它一刀切
/// 会误杀正常答案。`http(s)://` 在客观题里只可能是接口地址被当成了答案。
const List<String> kBankNonAnswerMarks = <String>[
  'http://',
  'https://',
  'token',
];

/// 题库答案 → 按题型校验。判不过返回带 [BankCheck.reject] 的结果。
BankCheck checkBankAnswer(QuestionSnapshot q, String raw) {
  final String text = raw.trim();
  if (text.isEmpty) return const BankCheck(reject: '题库没有给出答案');

  switch (q.type) {
    case AnswerQuestionType.single:
      if (_markedAsNoise(text)) return _noise;
      final String one = _letterOf(text, q);
      if (one.isEmpty) {
        return const BankCheck(reject: '题库返回的不是选项字母');
      }
      return BankCheck(letters: <String>[one]);

    case AnswerQuestionType.multiple:
      if (_markedAsNoise(text)) return _noise;
      final List<String> parts = text
          .split(RegExp(r'[#,,、|;；/\s]+'))
          .map((String e) => e.trim())
          .where((String e) => e.isNotEmpty)
          .toList(growable: false);
      // 「AC」这种连写：拆不开时逐字符拆，但只在全是字母时才拆。
      final List<String> tokens = parts.length > 1
          ? parts
          : RegExp(r'^[A-Za-z]{2,}$').hasMatch(text)
              ? text.split('')
              : parts;
      final List<String> letters = <String>[];
      for (final String t in tokens) {
        final String one = _letterOf(t, q);
        // 多选里任何一段落不成字母，整条答案就不可信（可能是半句提示语）。
        if (one.isEmpty) {
          return const BankCheck(reject: '题库返回的不是完整的一组选项字母');
        }
        if (!letters.contains(one)) letters.add(one);
      }
      if (letters.length < 2) {
        return const BankCheck(reject: '多选题只返回了一个选项');
      }
      return BankCheck(letters: letters);

    case AnswerQuestionType.judge:
      if (_markedAsNoise(text)) return _noise;
      final String? verdict = _judgeOf(text, q);
      if (verdict == null) {
        return const BankCheck(reject: '题库返回的不是「对 / 错」');
      }
      return BankCheck(letters: <String>[verdict]);

    case AnswerQuestionType.blank:
    case AnswerQuestionType.unknown:
      if (looksLikeBankError(text)) return _noise;
      if (text.length > 200) {
        return BankCheck(reject: '答案长 ${text.length} 字，不像填空/主观题答案');
      }
      // 注意：这里**不**按「含 http:// / token」拒。填空的合法答案就可能是个网址或
      // 「token」这个词，一刀切会误杀；真机那条提示语由 [looksLikeBankError] 拦。
      final List<String> blanks = text
          .split('#')
          .map((String e) => e.trim())
          .where((String e) => e.isNotEmpty)
          .toList(growable: false);
      if (blanks.isEmpty) return const BankCheck(reject: '题库没有给出答案');
      return BankCheck(blanks: blanks);
  }
}

const BankCheck _noise = BankCheck(reject: '题库返回的是错误提示，不是答案');

/// 客观题答案里出现接口地址 / `token` 这类词：只可能是提示语。
bool _markedAsNoise(String text) {
  final String lower = text.toLowerCase();
  for (final String mark in kBankNonAnswerMarks) {
    if (lower.contains(mark)) return true;
  }
  return false;
}

/// 从一段文本里抠出**唯一**一个页面字母；抠不出或对不上选项就返回空串。
///
/// 认这些写法：`A`、`A.`、`A、`、`(A)`、`选A`、`答案是 A`、`A. 甲的描述`；
/// 只给文本时按选项文本比，唯一命中才转字母。
String _letterOf(String raw, QuestionSnapshot q) {
  final String s = raw.trim();
  if (s.isEmpty) return '';
  final RegExpMatch? bare = RegExp(
    r'^[\s（(【\[]*(?:答案|选项|选)?\s*(?:是|为)?\s*[:：]?\s*([A-Za-z])'
    r'\s*[)）】\]]?\s*[.、．:：]?\s*$',
  ).firstMatch(s);
  if (bare != null) return _pageLetter(bare.group(1)!, q);

  // 「A. 甲的描述」：文本优先（选项在页面上可能被打乱），文本对不上再按字母。
  final RegExpMatch? labelled = RegExp(
    r'^[\s（(【\[]*([A-Za-z])\s*[.、．:：)）】\]]+\s*(\S.*)$',
  ).firstMatch(s);
  if (labelled != null) {
    final String byText = _letterByText(labelled.group(2)!, q);
    return byText.isNotEmpty ? byText : _pageLetter(labelled.group(1)!, q);
  }
  return _letterByText(s, q);
}

/// 字母 → 页面原始字母。选项为空时无从校验，按大写原样收（填写阶段会自己报错）。
String _pageLetter(String letter, QuestionSnapshot q) {
  final String want = letter.trim().toUpperCase();
  if (q.options.isEmpty) return want;
  for (final AnswerOption o in q.options) {
    if (o.letter.toUpperCase() == want) return o.letter;
  }
  return '';
}

/// 按选项文本找字母：整串相等优先；再试「一方包含另一方」，但要求短的那侧
/// 至少两个字，免得「对」这种单字把判断题/短选项全带跑。
String _letterByText(String text, QuestionSnapshot q) {
  final String want = _normalize(text);
  if (want.isEmpty || q.options.isEmpty) return '';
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

const Set<String> _trueWords = <String>{
  '对', '正确', '是', '√', '✓', 't', 'true', '1', 'yes', 'y', 'a',
};
const Set<String> _falseWords = <String>{
  '错', '错误', '否', '×', '✗', 'x', 'f', 'false', '0', 'no', 'n', 'b',
};

/// 判断题归一成页面字母；归一不了返回 null。
String? _judgeOf(String raw, QuestionSnapshot q) {
  final String norm = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[\s（）()【】\[\]「」]'), '')
      .replaceAll(RegExp(r'[.、．:：]+$'), '');
  if (_trueWords.contains(norm)) return _judgeLetter(q, 'true');
  if (_falseWords.contains(norm)) return _judgeLetter(q, 'false');
  // 题库直接给了选项字母（"A"）时也认，但要真的在这个题目的选项里。
  if (norm.length == 1) {
    final String byLetter = _pageLetter(norm, q);
    if (byLetter.isNotEmpty) return byLetter;
  }
  return null;
}

String _judgeLetter(QuestionSnapshot q, String want) {
  for (final AnswerOption o in q.options) {
    if (o.letter == want) return o.letter;
  }
  // 页面没给 data=true/false 时，按位置：第 1 个选项 = 对，最后 1 个 = 错。
  if (q.options.isEmpty) return want == 'true' ? 'A' : 'B';
  return want == 'true' ? q.options.first.letter : q.options.last.letter;
}

String _normalize(String s) =>
    s.replaceAll(RegExp(r'[\s\p{P}]', unicode: true), '').toLowerCase();
