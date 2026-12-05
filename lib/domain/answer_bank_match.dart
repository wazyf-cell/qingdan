/// 题库命中与题干匹配：题库给的题干常带自己的编号与题型标注，直接等值比较
/// 命中率很低，所以先归一再按字符二重组（Dice）算相似度。
library;

import 'dart:convert';

import 'answer_bank_model.dart';
import 'answer_bank_validate.dart';
import 'answer_models.dart';
import 'answer_prompts.dart';

/// 题干归一：去序号、去「(单选题)」、去空白与标点，只留可比对的内容。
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
///
/// 先过 [checkBankAnswer]：判不过的答案**当未命中**返回 `null`，调用方照原样
/// 继续问下一个库或落 AI。这一步是真机 bug 的修法——「当前题库未连接，请前往
/// xxx 获取配置」曾经被当成合法答案填进简答题框。
QuestionAnswer? answerFromBank(QuestionSnapshot q, BankHit hit,
    {String label = ''}) {
  final BankCheck check = checkBankAnswer(q, hit.answer);
  if (!check.ok) return null;
  final QuestionAnswer parsed = parseAnswer(
    q,
    jsonEncode(<String, Object?>{
      'answer': _bankAnswerValue(q, hit.answer),
      'confidence': 1,
      'explanation':
          hit.explanation.trim().isEmpty ? '来自题库' : hit.explanation.trim(),
    }),
  );
  // 校验过了仍解析不出（比如 `A. 某描述` 的文本在选项里对不上）：同样当未命中。
  if (parsed.isFailure) return null;
  return parsed.withSource(AnswerSourceKind.bank, label: label);
}

/// `#` 是题库圈的答案分隔符（icodef / enncy / lemon 与 tikuAdapter 的
/// `allAnswer` 都用它）。填空题本来就被 `_blanksOf` 按 `#` 拆，原样传；
/// 其余题型把 `#` 换成 `,`，让 `_lettersOf` 能按分隔符拆成多个字母。
Object _bankAnswerValue(QuestionSnapshot q, String raw) {
  final String text = raw.trim();
  if (!text.contains('#')) return text;
  if (q.type == AnswerQuestionType.blank) return text;
  final List<String> parts = text
      .split('#')
      .map((String e) => e.trim())
      .where((String e) => e.isNotEmpty)
      .toList(growable: false);
  if (parts.isEmpty) return text;
  return parts.join(',');
}