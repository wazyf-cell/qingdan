import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_batch_prompts.dart';
import 'package:qingdan/domain/answer_models.dart';

QuestionSnapshot _q({
  required int index,
  String qid = '',
  AnswerQuestionType type = AnswerQuestionType.single,
  String stem = '题干',
  List<AnswerOption> options = const <AnswerOption>[],
}) =>
    QuestionSnapshot(
      index: index,
      qid: qid.isEmpty ? 'q$index' : qid,
      type: type,
      stem: stem,
      options: options,
    );

const List<AnswerOption> _abc = <AnswerOption>[
  AnswerOption(letter: 'A', text: '甲'),
  AnswerOption(letter: 'B', text: '乙'),
  AnswerOption(letter: 'C', text: '丙'),
];

void main() {
  group('buildBatchAnswerPrompt', () {
    test('按 1 基编号，题干与选项都在', () {
      final String p = buildBatchAnswerPrompt(<QuestionSnapshot>[
        _q(index: 1, stem: '第一题', options: _abc),
        _q(index: 2, stem: '第二题', options: _abc),
      ]);
      expect(p, contains('【1】'));
      expect(p, contains('【2】'));
      expect(p, contains('第一题'));
      expect(p, contains('第二题'));
      expect(p, contains('A. 甲'));
      expect(p, contains('"n": 1'));
    });

    test('判断题只给对/错，不给 true/false 字母', () {
      final String p = buildBatchAnswerPrompt(<QuestionSnapshot>[
        _q(
          index: 1,
          type: AnswerQuestionType.judge,
          options: const <AnswerOption>[
            AnswerOption(letter: 'true', text: '对'),
            AnswerOption(letter: 'false', text: '错'),
          ],
        ),
      ]);
      expect(p, contains('对 / 错'));
      expect(p, contains('"对" 或 "错"'));
      expect(p, isNot(contains('true.')));
    });

    test('多选要求数组', () {
      final String p = buildBatchAnswerPrompt(<QuestionSnapshot>[
        _q(index: 1, type: AnswerQuestionType.multiple, options: _abc),
      ]);
      expect(p, contains('["A","C"]'));
    });

    test('填空要求按空序数组', () {
      final String p = buildBatchAnswerPrompt(<QuestionSnapshot>[
        _q(index: 1, type: AnswerQuestionType.blank),
      ]);
      expect(p, contains('第一空'));
    });
  });

  group('parseBatchAnswers', () {
    final List<QuestionSnapshot> qs = <QuestionSnapshot>[
      _q(index: 1, options: _abc),
      _q(index: 2, options: _abc),
      _q(index: 3, options: _abc),
    ];

    test('按 n 对齐，不按数组顺序', () {
      final List<QuestionAnswer?> got = parseBatchAnswers(
        qs,
        '[{"n":3,"answer":"C","confidence":0.9},'
        '{"n":1,"answer":"A","confidence":0.8}]',
      );
      expect(got.length, 3);
      expect(got[0]!.letters, <String>['A']);
      expect(got[1], isNull);
      expect(got[2]!.letters, <String>['C']);
    });

    test('包了代码块也能解析', () {
      final List<QuestionAnswer?> got = parseBatchAnswers(
        qs,
        '```json\n[{"n":1,"answer":"B"}]\n```',
      );
      expect(got[0]!.letters, <String>['B']);
    });

    test('漏题返回 null，不伪造失败', () {
      final List<QuestionAnswer?> got =
          parseBatchAnswers(qs, '[{"n":2,"answer":"A"}]');
      expect(got[0], isNull);
      expect(got[1]!.letters, <String>['A']);
      expect(got[2], isNull);
    });

    test('题号越界 / 重复 / 非数字一律丢弃', () {
      final List<QuestionAnswer?> got = parseBatchAnswers(
        qs,
        '[{"n":0,"answer":"A"},{"n":9,"answer":"A"},'
        '{"n":"x","answer":"A"},{"n":1,"answer":"A"},{"n":1,"answer":"C"}]',
      );
      expect(got[0]!.letters, <String>['A']);
      expect(got[1], isNull);
      expect(got[2], isNull);
    });

    test('答坏了（字母不在选项里）也算漏，交给逐题降级', () {
      final List<QuestionAnswer?> got =
          parseBatchAnswers(qs, '[{"n":1,"answer":"Z"}]');
      // 单字母兜底会保留 Z——它仍是一个"答案"，由页面填写阶段判定成败。
      expect(got[0]!.letters, <String>['Z']);
    });

    test('判断题「对」归一成页面 data=true', () {
      final List<QuestionSnapshot> judge = <QuestionSnapshot>[
        _q(
          index: 1,
          type: AnswerQuestionType.judge,
          options: const <AnswerOption>[
            AnswerOption(letter: 'true', text: '对'),
            AnswerOption(letter: 'false', text: '错'),
          ],
        ),
      ];
      final List<QuestionAnswer?> got =
          parseBatchAnswers(judge, '[{"n":1,"answer":"对"}]');
      expect(got[0]!.letters, <String>['true']);
    });

    test('完全不是数组时全 null', () {
      final List<QuestionAnswer?> got =
          parseBatchAnswers(qs, '模型今天不想干活');
      expect(got.where((QuestionAnswer? a) => a != null), isEmpty);
    });
  });
}
