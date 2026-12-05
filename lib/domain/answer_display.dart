/// 作答结果给人看的文本（纯函数，无 IO，可单测）。
///
/// 为什么单独一层：判断题在页面上的选项字母就是 `data="true"` / `data="false"`
/// （个别卷子是 `A`/`B`），这是**提交时要用的原值**，不能改；但摆到预览、
/// 明细里就成了「第 3 题 · 判断题 · true」，用户得自己在脑子里翻译一次。
/// 2026-12-05 真机验收时整卷预览就是这样，所以显示层统一归一成「对」「错」，
/// 填页仍然用 [QuestionAnswer.letters] 里没动过的原值。
library;

import 'answer_models.dart';

/// 判断题字母归一成「对」「错」。
///
/// 认不出就原样返回：宁可露出原值，也不要把一个未知答案硬翻译成对错。
String judgeAnswerLabel(String letter) {
  final String n = letter.trim().toLowerCase();
  if (const <String>{'true', 't', '对', '正确', '是', '√', '✓', 'a', '1', 'yes', 'y'}
      .contains(n)) {
    return '对';
  }
  if (const <String>{'false', 'f', '错', '错误', '否', '×', '✗', 'b', '2', 'no', 'n'}
      .contains(n)) {
    return '错';
  }
  return letter.trim();
}

/// 一道题的答案核心文本（不含置信度与来源）。
///
/// - 判断题：字母归一成「对」「错」；
/// - 选择题：字母直接拼起来（`AC`）；
/// - 填空/简答：多个空用「 / 」分隔。
///
/// [type] 为 null 时按选择题处理——调用方拿不到题型时，原值至少还是原值。
String answerCoreText(QuestionAnswer a, {AnswerQuestionType? type}) {
  if (a.letters.isNotEmpty) {
    if (type == AnswerQuestionType.judge) {
      return a.letters.map(judgeAnswerLabel).join('、');
    }
    return a.letters.join('');
  }
  return a.blanks.join(' / ');
}
