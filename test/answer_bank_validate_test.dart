import 'package:flutter_test/flutter_test.dart';
import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_models.dart';

QuestionSnapshot _q(
  String stem, {
  AnswerQuestionType type = AnswerQuestionType.single,
  List<AnswerOption> options = const <AnswerOption>[],
  bool subjective = false,
}) {
  return QuestionSnapshot(
    index: 0,
    qid: 'q',
    type: type,
    stem: stem,
    options: options,
    subjective: subjective,
  );
}

const List<AnswerOption> _abc = <AnswerOption>[
  AnswerOption(letter: 'A', text: '甲'),
  AnswerOption(letter: 'B', text: '乙'),
  AnswerOption(letter: 'C', text: '丙'),
];

const List<AnswerOption> _tf = <AnswerOption>[
  AnswerOption(letter: 'A', text: '对'),
  AnswerOption(letter: 'B', text: '错'),
];

void main() {
  group('单选', () {
    test('裸字母 / 带标点 / 带括号 / 带「答案」前缀都归一', () {
      for (final String raw in <String>[
        'B', 'b', 'B.', 'B、', '(B)', '（B）', '选B', '答案是 B', '选项：B',
      ]) {
        final BankCheck c = checkBankAnswer(_q('质数', options: _abc), raw);
        expect(c.ok, isTrue, reason: raw);
        expect(c.letters, <String>['B'], reason: raw);
      }
    });

    test('只给选项文本时按文本反查字母', () {
      final BankCheck c =
          checkBankAnswer(_q('质数', options: _abc), '乙');
      expect(c.ok, isTrue);
      expect(c.letters, <String>['B']);
    });

    test('「B. 乙的描述」：文本优先于字母（页面可能打乱）', () {
      final BankCheck c =
          checkBankAnswer(_q('质数', options: _abc), 'A. 丙');
      expect(c.ok, isTrue);
      expect(c.letters, <String>['C']);
    });

    test('不是字母就拒绝', () {
      for (final String raw in <String>[
        '当前题库未连接，请前往 xxx 获取配置',
        '暂无答案',
        '以上都对',
      ]) {
        final BankCheck c = checkBankAnswer(_q('质数', options: _abc), raw);
        expect(c.ok, isFalse, reason: raw);
        expect(c.reject, '题库返回的不是选项字母');
      }
    });

    test('字母不在本题选项里也拒绝', () {
      final BankCheck c = checkBankAnswer(_q('质数', options: _abc), 'D');
      expect(c.ok, isFalse);
      expect(c.reject, '题库返回的不是选项字母');
    });

    test('空答案拒绝', () {
      expect(checkBankAnswer(_q('质数', options: _abc), '   ').ok, isFalse);
    });
  });

  group('多选', () {
    test('# , 、 空格分隔与连写都拆开', () {
      for (final String raw in <String>[
        'A#C', 'A,C', 'A、C', 'A C', 'AC', 'A#C#C',
      ]) {
        final BankCheck c = checkBankAnswer(
            _q('多选', type: AnswerQuestionType.multiple, options: _abc), raw);
        expect(c.ok, isTrue, reason: raw);
        expect(c.letters, <String>['A', 'C'], reason: raw);
      }
    });

    test('只有一个字母算未命中', () {
      final BankCheck c = checkBankAnswer(
          _q('多选', type: AnswerQuestionType.multiple, options: _abc), 'A');
      expect(c.ok, isFalse);
      expect(c.reject, '多选题只返回了一个选项');
    });

    test('一段落不成字母，整条不可信', () {
      final BankCheck c = checkBankAnswer(
          _q('多选', type: AnswerQuestionType.multiple, options: _abc),
          'A#当前题库未连接');
      expect(c.ok, isFalse);
      expect(c.reject, '题库返回的不是完整的一组选项字母');
    });

    test('字母不在选项里也算不可信', () {
      final BankCheck c = checkBankAnswer(
          _q('多选', type: AnswerQuestionType.multiple, options: _abc), 'A#D');
      expect(c.ok, isFalse);
    });
  });

  group('判断', () {
    test('对的一侧全部归一成第 1 个选项', () {
      for (final String raw in <String>[
        '对', '正确', '是', '√', '✓', 'T', 'true', '1', 'yes', 'Y', 'A',
      ]) {
        final BankCheck c = checkBankAnswer(
            _q('判断', type: AnswerQuestionType.judge, options: _tf), raw);
        expect(c.ok, isTrue, reason: raw);
        expect(c.letters, <String>['A'], reason: raw);
      }
    });

    test('错的一侧全部归一成最后一个选项', () {
      for (final String raw in <String>[
        '错', '错误', '否', '×', '✗', 'F', 'false', '0', 'no', 'N', 'B',
      ]) {
        final BankCheck c = checkBankAnswer(
            _q('判断', type: AnswerQuestionType.judge, options: _tf), raw);
        expect(c.ok, isTrue, reason: raw);
        expect(c.letters, <String>['B'], reason: raw);
      }
    });

    test('认不出对错就拒绝', () {
      final BankCheck c = checkBankAnswer(
          _q('判断', type: AnswerQuestionType.judge, options: _tf),
          '当前题库未连接');
      expect(c.ok, isFalse);
      expect(c.reject, '题库返回的不是「对 / 错」');
    });

    test('选项字母是 true/false 时按字母认', () {
      const List<AnswerOption> opts = <AnswerOption>[
        AnswerOption(letter: 'false', text: '错误'),
        AnswerOption(letter: 'true', text: '正确'),
      ];
      final BankCheck c = checkBankAnswer(
          _q('判断', type: AnswerQuestionType.judge, options: opts), '对');
      expect(c.ok, isTrue);
      expect(c.letters, <String>['true']);
    });
  });

  group('填空与主观', () {
    test('普通填空原样通过，多空按 # 拆', () {
      final BankCheck c = checkBankAnswer(
          _q('1+1=__，2+2=__', type: AnswerQuestionType.blank), '2#4');
      expect(c.ok, isTrue);
      expect(c.blanks, <String>['2', '4']);
    });

    test('填空里出现 token / http:// 是正常答案，不拦', () {
      for (final String raw in <String>[
        'token',
        'https://example.com',
        'JWT 的三段是 header / payload / signature',
      ]) {
        final BankCheck c =
            checkBankAnswer(_q('填空', type: AnswerQuestionType.blank), raw);
        expect(c.ok, isTrue, reason: raw);
      }
    });

    test('主观题成段正文通过', () {
      final BankCheck c = checkBankAnswer(
          _q('简述 TCP 三次握手', type: AnswerQuestionType.blank,
              subjective: true),
          '客户端先发 SYN，服务端回 SYN+ACK，客户端再回 ACK，连接建立。');
      expect(c.ok, isTrue);
      expect(c.blanks, hasLength(1));
    });

    test('超长文本当提示语拒绝', () {
      final BankCheck c = checkBankAnswer(
          _q('填空', type: AnswerQuestionType.blank), 'x' * 201);
      expect(c.ok, isFalse);
      expect(c.reject, contains('不像填空/主观题答案'));
    });

    test('错误提示文案一律拒绝', () {
      for (final String raw in <String>[
        '当前题库未连接，请前往 xxx 获取配置',
        '未找到答案',
        '配置过期，请联系客服',
        '接口异常',
      ]) {
        final BankCheck c =
            checkBankAnswer(_q('填空', type: AnswerQuestionType.blank), raw);
        expect(c.ok, isFalse, reason: raw);
        expect(c.reject, '题库返回的是错误提示，不是答案');
      }
    });
  });

  group('真机污染串', () {
    const String pollution = '当前题库未连接，请前往 https://x.y/z 获取配置';

    test('每种题型都拒绝，不会填进卷子', () {
      for (final AnswerQuestionType type in AnswerQuestionType.values) {
        final BankCheck c = checkBankAnswer(
          _q('题干', type: type, options: type == AnswerQuestionType.judge
              ? _tf
              : _abc),
          pollution,
        );
        expect(c.ok, isFalse, reason: '$type');
      }
    });

    test('answerFromBank 对污染串返回 null（当未命中）', () {
      for (final AnswerQuestionType type in AnswerQuestionType.values) {
        final QuestionAnswer? a = answerFromBank(
          _q('题干', type: type, options: type == AnswerQuestionType.judge
              ? _tf
              : _abc),
          const BankHit(question: '题干', answer: pollution),
        );
        expect(a, isNull, reason: '$type');
      }
    });

    test('合法答案仍然能穿过 answerFromBank', () {
      final QuestionAnswer? a = answerFromBank(
        _q('质数', options: _abc),
        const BankHit(question: '质数', answer: 'B'),
      );
      expect(a, isNotNull);
      expect(a!.letters, <String>['B']);
      expect(a.source, AnswerSourceKind.bank);
    });
  });
}
