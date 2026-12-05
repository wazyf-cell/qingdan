import 'package:flutter_test/flutter_test.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_solver.dart';

QuestionSnapshot _q(
  String stem, {
  AnswerQuestionType type = AnswerQuestionType.blank,
  bool subjective = false,
}) {
  return QuestionSnapshot(
    index: 1,
    qid: '100',
    type: type,
    stem: stem,
    options: const <AnswerOption>[],
    subjective: subjective,
  );
}

QuestionAnswer _hit(QuestionSnapshot q, String text) => QuestionAnswer(
      index: q.index,
      qid: q.qid,
      letters: const <String>[],
      blanks: <String>[text],
      confidence: 0.9,
    );

void main() {
  group('主观题不问题库', () {
    test('简答题一次题库请求都不发，直接交给 AI', () async {
      int calls = 0;
      final AnswerSolver solver = AnswerSolver(
        bank: (QuestionSnapshot q) async {
          calls++;
          return _hit(q, '题库给的干瘪答案');
        },
      );

      final Answered? got = await solver.bankSolve(
        _q('试述五四运动的历史意义。', subjective: true),
      );

      expect(got, isNull);
      expect(calls, 0);
    });

    test('同样一题把 subjective 去掉就会去问题库', () async {
      int calls = 0;
      final AnswerSolver solver = AnswerSolver(
        bank: (QuestionSnapshot q) async {
          calls++;
          return _hit(q, '北京');
        },
      );

      final Answered? got = await solver.bankSolve(_q('中国的首都是____'));

      expect(calls, 1);
      expect(got, isNotNull);
      expect(got!.answer.blanks, <String>['北京']);
    });
  });

  group('题库返回值判定', () {
    test('题库回了失败标记时当作未命中，不把失败当答案', () async {
      final AnswerSolver solver = AnswerSolver(
        bank: (QuestionSnapshot q) async =>
            QuestionAnswer.failure(q.index, q.qid, '超时'),
      );

      expect(await solver.bankSolve(_q('中国的首都是____')), isNull);
    });

    test('题库抛异常时吞掉并返回 null，留给 AI 兜底', () async {
      final AnswerSolver solver = AnswerSolver(
        bank: (QuestionSnapshot q) async => throw Exception('网络断了'),
      );

      expect(await solver.bankSolve(_q('中国的首都是____')), isNull);
    });

    test('题库未配置时返回 null', () async {
      final AnswerSolver solver = AnswerSolver();
      expect(await solver.bankSolve(_q('中国的首都是____')), isNull);
    });
  });

  group('solve 的先后顺序', () {
    test('题库命中就不走 AI（未配 AI 也不会报失败）', () async {
      final AnswerSolver solver = AnswerSolver(
        bank: (QuestionSnapshot q) async => _hit(q, '北京'),
      );

      final Answered got = await solver.solve(_q('中国的首都是____'));

      expect(got.answer.blanks, <String>['北京']);
      expect(got.answer.source, AnswerSourceKind.bank);
      expect(got.answer.isFailure, isFalse);
      expect(got.inputTokens, 0);
      expect(got.outputTokens, 0);
    });

    test('题库未命中且没有 AI 配置时记失败，来源记 none', () async {
      final AnswerSolver solver = AnswerSolver(
        bank: (QuestionSnapshot q) async => null,
      );

      final Answered got = await solver.solve(_q('中国的首都是____'));

      expect(got.answer.isFailure, isTrue);
      expect(got.answer.source, AnswerSourceKind.none);
    });
  });
}
