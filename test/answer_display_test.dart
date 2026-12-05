/// 答案的显示归一：页面存的是 `data="true|false"`，界面上必须写「对」「错」。
///
/// 2026-12-05 真机验收：整卷预览里第 3 题显示成「判断题 · true」，用户得自己
/// 在脑子里翻译一次。这里钉住「显示归一、填页原值不动」这条边界。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_display.dart';
import 'package:qingdan/domain/answer_models.dart';

QuestionAnswer _a(List<String> letters,
        {List<String> blanks = const <String>[], double confidence = 0.95}) =>
    QuestionAnswer(
      index: 1,
      qid: 'q1',
      letters: letters,
      blanks: blanks,
      confidence: confidence,
    );

void main() {
  test('判断题字母全部归一成「对」「错」：true/false、A/B、对/错 都认', () {
    expect(judgeAnswerLabel('true'), '对');
    expect(judgeAnswerLabel('TRUE'), '对');
    expect(judgeAnswerLabel('false'), '错');
    expect(judgeAnswerLabel('A'), '对');
    expect(judgeAnswerLabel('B'), '错');
    expect(judgeAnswerLabel('对'), '对');
    expect(judgeAnswerLabel('错'), '错');
    expect(judgeAnswerLabel('1'), '对');
    expect(judgeAnswerLabel('2'), '错');
  });

  test('认不出的字母原样返回，不硬翻成对错', () {
    expect(judgeAnswerLabel('C'), 'C');
    expect(judgeAnswerLabel('  '), '');
  });

  test('判断题走归一路径，选择题字母照原样拼', () {
    expect(answerCoreText(_a(<String>['true']), type: AnswerQuestionType.judge),
        '对');
    expect(answerCoreText(_a(<String>['false']), type: AnswerQuestionType.judge),
        '错');
    expect(answerCoreText(_a(<String>['A', 'C'])),
        'AC');
    // 拿不到题型时按选择题处理：宁可露原值，也不猜。
    expect(answerCoreText(_a(<String>['true'])), 'true');
  });

  test('填空多空用斜杠分隔，判断题没有字母时也不吃空', () {
    expect(answerCoreText(_a(const <String>[], blanks: <String>['北京', '上海'])),
        '北京 / 上海');
    expect(answerCoreText(_a(const <String>[])), '');
  });
}
