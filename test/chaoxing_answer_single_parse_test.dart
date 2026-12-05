import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_parse.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

String _pageJson(
  int current,
  int total,
  String qid,
  String stem, {
  String type = '单选题',
  List<Map<String, String>>? options,
  List<String> images = const <String>[],
}) =>
    jsonEncode(<String, Object?>{
      'current': current,
      'total': total,
      'url': 'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/doHomeWork',
      'questions': <Map<String, Object?>>[
        <String, Object?>{
          'index': current,
          'qid': qid,
          'scope': '',
          'type': type,
          'stem': stem,
          'options': options ??
              <Map<String, String>>[
                <String, String>{'letter': 'A', 'text': '选项A'},
                <String, String>{'letter': 'B', 'text': '选项B'},
              ],
          'images': images,
        },
      ],
    });

void main() {
  test('单题页 URL 判定 / 进度文本 / 题干题号', () {
    expect(
        isSinglePageUrl(
            'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/doHomeWork?a=1'),
        isTrue);
    expect(
        isSinglePageUrl(
            'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/task-work'),
        isFalse);
    expect(isSinglePageUrl(null), isFalse);
    expect(parseProgressText('1/49'), (current: 1, total: 49));
    expect(parseProgressText('第 5 题 / 共 49 题'), (current: 5, total: 49));
    expect(parseProgressText('没有进度'), isNull);
    expect(questionNumberFromStem('12. 题干'), 12);
    expect(questionNumberFromStem('3、题干'), 3);
    expect(questionNumberFromStem('（单选题）7. 题干'), 7);
    expect(questionNumberFromStem('题干'), isNull);
  });

  test('选项去重：字母大小写不重复，缺字母按 A/B 补位', () {
    final List<AnswerOption> out = dedupeOptions(<AnswerOption>[
      const AnswerOption(letter: 'A', text: '北京'),
      const AnswerOption(letter: 'a', text: '北京'),
      const AnswerOption(letter: '', text: '未知'),
      const AnswerOption(letter: '', text: '未知'),
    ]);
    expect(out.length, 2);
    expect(out.first.letter, 'A');
    expect(out[1].letter, 'B');
  });

  test('题型归一：中文/英文/className 线索', () {
    expect(singleQuestionType('单选题'), AnswerQuestionType.single);
    expect(singleQuestionType('多选题'), AnswerQuestionType.multiple);
    expect(singleQuestionType('判断题'), AnswerQuestionType.judge);
    expect(singleQuestionType('填空题'), AnswerQuestionType.blank);
    expect(singleQuestionType('简答题'), AnswerQuestionType.blank);
    // 复合题是「一组小题」，小题本身就是带选项的客观题，按单选起步
    // （小问标题写「多选题」时再由 subQuestionType 提级）。
    expect(singleQuestionType('复合题'), AnswerQuestionType.single);
    expect(singleQuestionType('', className: 'multipleQuesId'),
        AnswerQuestionType.multiple);
    expect(isEssayType('简答题'), isTrue);
    expect(isEssayType('填空题'), isFalse);
  });

  test('题型归一：多小问模板与主观题（真机抓包的题型名）', () {
    // 名词解释没有独立枚举，走填空通道写 UEditor，并按简答处理。
    expect(singleQuestionType('名词解释'), AnswerQuestionType.blank);
    expect(isEssayType('名词解释'), isTrue);
    expect(isEssayType('论述题'), isTrue);
    // 共用选项题（type=20）与阅读理解（type=15）都是「一组小题 + 选项」。
    expect(singleQuestionType('共用选项题'), AnswerQuestionType.single);
    expect(singleQuestionType('阅读理解'), AnswerQuestionType.single);
    // 小问自带题型时以它为准：阅读里的多选题仍要多选。
    expect(singleQuestionType('多选题'), AnswerQuestionType.multiple);
    expect(isEssayType('共用选项题'), isFalse);
  });

  test('整卷提取：复合题小题有题型，不再落到「未知题型」', () {
    final List<QuestionSnapshot> qs = parseExtractedQuestions(jsonEncode(
      <Object?>[
        <String, Object?>{
          'qid': '106',
          'scope': '106a',
          'type': '复合题',
          'stem': '6. 阅读材料，回答下面两小题。 （1）太阳每天从哪个方向升起？',
          'options': <Map<String, String>>[
            <String, String>{'letter': 'A', 'text': '东边'},
            <String, String>{'letter': 'B', 'text': '西边'},
          ],
        },
        <String, Object?>{
          'qid': '106',
          'scope': '106b',
          'type': '复合题',
          'stem': '6. 阅读材料。（多选题）（2）下列哪些属于恒星？',
          'options': <Map<String, String>>[
            <String, String>{'letter': 'A', 'text': '太阳'},
            <String, String>{'letter': 'B', 'text': '月亮'},
          ],
        },
      ],
    ));
    expect(qs.length, 2);
    expect(qs[0].type, AnswerQuestionType.single);
    expect(qs[0].scope, '106a');
    expect(qs[1].type, AnswerQuestionType.multiple,
        reason: '小问标题写了「多选题」就提级');
  });

  test('subQuestionType 只对容器类题型按小问标题提级', () {
    expect(subQuestionType(AnswerQuestionType.single, '单选题', '（多选题）选出'),
        AnswerQuestionType.single);
    expect(subQuestionType(AnswerQuestionType.single, '复合题', '（多选题）选出'),
        AnswerQuestionType.multiple);
    expect(subQuestionType(AnswerQuestionType.blank, '复合题', '多选题'),
        AnswerQuestionType.blank);
  });

  test('单题提取解析：题号/选项/图片/简答标记', () {
    final SinglePageData? data = parseSinglePage(_pageJson(
      7,
      49,
      'q7',
      '7. 请简述题干',
      type: '简答题',
      options: <Map<String, String>>[
        <String, String>{'letter': 'A', 'text': '北京'},
        <String, String>{'letter': 'A', 'text': '北京'},
      ],
      images: <String>['https://img/x.png'],
    ));
    expect(data, isNotNull);
    expect(data!.current, 7);
    expect(data.total, 49);
    expect(data.questions.single.type, AnswerQuestionType.blank);
    expect(data.isEssay(data.questions.single), isTrue);
    expect(data.questions.single.options.length, 1);
    expect(data.questions.single.imageUrls.single, 'https://img/x.png');
    expect(parseSinglePage('not-json'), isNull);
    expect(parseSinglePage('[]'), isNull);
  });

  test('真机单题页原样载荷：qid/题号/题型/打乱的选项字母', () {
    // 2026-11-30 从 HONOR 真机导出的 page.html 抄下来的结构：qid 只在
    // #questionId、题号是 0 基的 #index、题型在 h2.titType、选项显示顺序
    // 被 randomOptions 打乱（B,C,A,D），真实字母在 orichoice。
    final SinglePageData? data = parseSinglePage(jsonEncode(<String, Object?>{
      'current': 1,
      'total': 49,
      'url': 'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/doHomeWork',
      'questions': <Map<String, Object?>>[
        <String, Object?>{
          'index': 1,
          'qid': '405948211',
          'scope': '',
          'type': '单选题',
          'className': 'pad30',
          'stem': '我国宪法规定，中华人民共和国的根本制度是：',
          'options': <Map<String, String>>[
            <String, String>{'letter': 'B', 'text': '社会主义制度'},
            <String, String>{'letter': 'C', 'text': '人民代表大会制度'},
            <String, String>{'letter': 'A', 'text': '人民民主专政制度'},
            <String, String>{'letter': 'D', 'text': '人民当家作主制度'},
          ],
          'images': <String>[],
        },
      ],
    }));
    expect(data, isNotNull);
    expect(data!.current, 1);
    expect(data.total, 49);
    final QuestionSnapshot q = data.questions.single;
    expect(q.qid, '405948211');
    expect(q.type, AnswerQuestionType.single);
    expect(q.options.map((AnswerOption o) => o.letter).join(), 'BCAD');
    // 题干里不含选项文本，模型不会把选项当题干。
    expect(q.stem.contains('社会主义制度'), isFalse);
  });

  test('题型原文带题号前缀也能归一', () {
    expect(singleQuestionType('1. 单选题'), AnswerQuestionType.single);
    expect(singleQuestionType('12. 判断题'), AnswerQuestionType.judge);
    expect(singleQuestionType('3. 多选题'), AnswerQuestionType.multiple);
  });

  test('导航结果解析：changed 缺失时按 before/after 对比', () {
    expect(parseAdvanceResult('{"changed":true,"picked":3}').changed, isTrue);
    expect(
        parseAdvanceResult(
                '{"before":{"current":1,"qid":"q1"},"after":{"current":2,"qid":"q2"}}')
            .changed,
        isTrue);
    expect(
        parseAdvanceResult(
                '{"before":{"current":1,"qid":"q1"},"after":{"current":1,"qid":"q1"}}')
            .changed,
        isFalse);
    expect(parseAdvanceResult(null).changed, isFalse);
    expect(missingRangeLabel(<int>[6, 7, 8, 10]), '第 6–8 题、第 10 题');
  });
}
