import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/domain/answer_prompts.dart';

QuestionSnapshot _q(AnswerQuestionType type,
        {List<AnswerOption> options = const <AnswerOption>[],
        bool subjective = false}) =>
    QuestionSnapshot(
      index: 1,
      qid: '100',
      type: type,
      stem: '题干',
      options: options,
      subjective: subjective,
    );

void main() {
  const List<AnswerOption> abcd = <AnswerOption>[
    AnswerOption(letter: 'A', text: '北京'),
    AnswerOption(letter: 'B', text: '上海'),
    AnswerOption(letter: 'C', text: '广州'),
    AnswerOption(letter: 'D', text: '深圳'),
  ];

  test('单选：字母直接命中', () {
    final QuestionAnswer a =
        parseAnswer(_q(AnswerQuestionType.single, options: abcd),
            '{"answer":"B","confidence":0.9,"explanation":"x"}');
    expect(a.letters, <String>['B']);
    expect(a.confidence, 0.9);
    expect(a.isFailure, isFalse);
    expect(a.isLowConfidence, isFalse);
  });

  test('单选：模型回了选项文本也能映射回字母', () {
    final QuestionAnswer a = parseAnswer(
        _q(AnswerQuestionType.single, options: abcd),
        '{"answer":"上海","confidence":0.8}');
    expect(a.letters, <String>['B']);
  });

  // 页面的显示字母是渲染产物，`orichoice` 才是真字母（真机 bug #2 的成因）。
  // 模型照着显示顺序回 "A"、文本却明确指着另一个选项时，文本是它真正在指的东西。
  test('字母与文本冲突时按文本纠正（含 "A. 文本" 写法）', () {
    // 页面把「上海」挂在 A 上，模型却把「上海」写成 B。
    const List<AnswerOption> shuffled = <AnswerOption>[
      AnswerOption(letter: 'A', text: '上海'),
      AnswerOption(letter: 'B', text: '北京'),
    ];
    final QuestionAnswer a = parseAnswer(
        _q(AnswerQuestionType.single, options: shuffled),
        '{"answer":"B. 上海","confidence":0.8}');
    expect(a.letters, <String>['A']);

    // 文本对不上任何选项时，字母仍然算数（不回退成失败）。
    final QuestionAnswer b = parseAnswer(
        _q(AnswerQuestionType.single, options: shuffled),
        '{"answer":"B. 南京","confidence":0.8}');
    expect(b.letters, <String>['B']);
  });

  test('多选的对象数组：按文本判，不按抄错的字母', () {
    const List<AnswerOption> shuffled = <AnswerOption>[
      AnswerOption(letter: 'A', text: '上海'),
      AnswerOption(letter: 'B', text: '北京'),
      AnswerOption(letter: 'C', text: '广州'),
    ];
    final QuestionAnswer a = parseAnswer(
        _q(AnswerQuestionType.multiple, options: shuffled),
        '{"answer":[{"letter":"C","text":"北京"},{"letter":"A","text":"广州"}],'
        '"confidence":0.8}');
    expect(a.letters, <String>['B', 'C']);
  });

  test('多选：数组与逗号串都拆开', () {
    final QuestionAnswer arr = parseAnswer(
        _q(AnswerQuestionType.multiple, options: abcd),
        '{"answer":["A","C"],"confidence":0.9}');
    expect(arr.letters, <String>['A', 'C']);

    final QuestionAnswer csv = parseAnswer(
        _q(AnswerQuestionType.multiple, options: abcd),
        '{"answer":"A,C","confidence":0.9}');
    expect(csv.letters, <String>['A', 'C']);

    final QuestionAnswer packed = parseAnswer(
        _q(AnswerQuestionType.multiple, options: abcd),
        '{"answer":"AC","confidence":0.9}');
    expect(packed.letters, <String>['A', 'C']);
  });

  test('判断题：对/错 映射到 true/false 选项', () {
    const List<AnswerOption> tf = <AnswerOption>[
      AnswerOption(letter: 'true', text: '正确'),
      AnswerOption(letter: 'false', text: '错误'),
    ];
    final QuestionAnswer yes = parseAnswer(_q(AnswerQuestionType.judge, options: tf),
        '{"answer":"正确","confidence":0.95}');
    expect(yes.letters, <String>['true']);
    final QuestionAnswer no = parseAnswer(_q(AnswerQuestionType.judge, options: tf),
        '{"answer":"错","confidence":0.95}');
    expect(no.letters, <String>['false']);
  });

  test('判断题：模型回 A/B 或 1/2 时按位置归一（真机「点击 0 次」的回归）', () {
    const List<AnswerOption> tf = <AnswerOption>[
      AnswerOption(letter: 'true', text: '对'),
      AnswerOption(letter: 'false', text: '错'),
    ];
    for (final String a in <String>['A', 'a', '1']) {
      final QuestionAnswer r = parseAnswer(
          _q(AnswerQuestionType.judge, options: tf),
          '{"answer":"$a","confidence":0.9}');
      expect(r.letters, <String>['true'], reason: 'answer=$a 应归一到 true');
    }
    for (final String a in <String>['B', 'b', '2']) {
      final QuestionAnswer r = parseAnswer(
          _q(AnswerQuestionType.judge, options: tf),
          '{"answer":"$a","confidence":0.9}');
      expect(r.letters, <String>['false'], reason: 'answer=$a 应归一到 false');
    }
  });

  test('判断题：选项字母是 true/false 时兜底取末位而不是首位', () {
    const List<AnswerOption> tf = <AnswerOption>[
      AnswerOption(letter: 'A', text: '对'),
      AnswerOption(letter: 'B', text: '错'),
    ];
    final QuestionAnswer no = parseAnswer(_q(AnswerQuestionType.judge, options: tf),
        '{"answer":"错","confidence":0.9}');
    expect(no.letters, <String>['B'], reason: '没有 data=true/false 时「错」必须落在第二个选项');
  });

  test('判断题提示词只暴露对/错，不暴露 true/false 字母', () {
    const List<AnswerOption> tf = <AnswerOption>[
      AnswerOption(letter: 'true', text: '对'),
      AnswerOption(letter: 'false', text: '错'),
    ];
    final String p =
        buildAnswerPrompt(_q(AnswerQuestionType.judge, options: tf));
    expect(p, contains('判断题'));
    expect(p, contains('"对" 或 "错"'));
    expect(p, isNot(contains('true. ')), reason: '不能把 true/false 当字母喂给模型');
    expect(p, isNot(contains('请返回一个选项字母')));
  });

  test('填空：按空序返回，支持 # 分隔', () {
    final QuestionAnswer a = parseAnswer(_q(AnswerQuestionType.blank),
        '{"answer":["第一空","第二空"],"confidence":0.6}');
    expect(a.blanks, <String>['第一空', '第二空']);
    expect(a.isLowConfidence, isTrue);

    final QuestionAnswer b = parseAnswer(
        _q(AnswerQuestionType.blank), '{"answer":"甲#乙","confidence":0.8}');
    expect(b.blanks, <String>['甲', '乙']);
  });

  test('代码块包裹仍能解析', () {
    final QuestionAnswer a = parseAnswer(_q(AnswerQuestionType.single, options: abcd),
        '```json\n{"answer":"C","confidence":0.9}\n```');
    expect(a.letters, <String>['C']);
  });

  test('非 JSON / 缺 answer 记为失败', () {
    expect(parseAnswer(_q(AnswerQuestionType.single, options: abcd), '答案是B').isFailure,
        isTrue);
    expect(parseAnswer(_q(AnswerQuestionType.single, options: abcd), '{"confidence":0.9}')
        .isFailure, isTrue);
  });

  test('解析失败不抛异常', () {
    expect(
      () => parseAnswer(_q(AnswerQuestionType.single, options: abcd), '???'),
      returnsNormally,
    );
  });

  test('主观题与填空要两套说法：简答要成段正文，填空要按空序', () {
    final String essay =
        buildAnswerPrompt(_q(AnswerQuestionType.blank, subjective: true));
    expect(essay, contains('主观题'));
    expect(essay, contains('一段完整'));
    expect(essay, isNot(contains('按空序返回填空题答案')));

    final String blank = buildAnswerPrompt(_q(AnswerQuestionType.blank));
    expect(blank, contains('按空序返回填空题答案'));
    expect(blank, isNot(contains('主观题')));
  });

  test('提示词包含题型、题干与选项字母', () {    final String p = buildAnswerPrompt(_q(AnswerQuestionType.single, options: abcd));
    expect(p, contains('单选题'));
    expect(p, contains('题干'));
    expect(p, contains('A. 北京'));
    expect(p, contains('选项字母'));
  });

  test('题型中文归一', () {
    expect(AnswerQuestionType.fromChaoxing('多选题'), AnswerQuestionType.multiple);
    expect(AnswerQuestionType.fromChaoxing('判断题'), AnswerQuestionType.judge);
    expect(AnswerQuestionType.fromChaoxing('填空题, 2.0 分'), AnswerQuestionType.blank);
    expect(AnswerQuestionType.fromChaoxing('单选题'), AnswerQuestionType.single);
    expect(AnswerQuestionType.fromChaoxing(''), AnswerQuestionType.unknown);
  });
}
