/// 一轮跑完后提示行的六种说法。
///
/// 每条分支都对应真机上见过的一种收尾状态；「取消」排最前是刻意的——
/// 取消时失败数等于总题数，按失败讲会误导用户以为答案错了。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_note.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

AnswerRunResult _result({
  bool canceled = false,
  bool stopped = false,
  bool singleMode = true,
  int total = 3,
  int succeeded = 3,
  int pending = 0,
  List<QuestionSnapshot>? questions,
  List<String> fillErrors = const <String>[],
}) =>
    AnswerRunResult(
      questions: questions ??
          <QuestionSnapshot>[
            for (int i = 1; i <= total; i++)
              QuestionSnapshot(
                index: i,
                qid: 'q$i',
                type: AnswerQuestionType.single,
                stem: '第 $i 题',
                options: const <AnswerOption>[],
              ),
          ],
      answers: const <QuestionAnswer>[],
      summary: AnswerSessionSummary(
        total: total,
        succeeded: succeeded,
        pending: pending,
        failed: total - succeeded - pending,
        inputTokens: 0,
        outputTokens: 0,
        startedAt: DateTime(2026, 12, 1),
        finishedAt: DateTime(2026, 12, 1),
      ),
      fillErrors: fillErrors,
      stopped: stopped,
      singleMode: singleMode,
      canceled: canceled,
    );

void main() {
  test('取消：先说页面没动，不要说成失败', () {
    final String note = answerNoteOf(_result(canceled: true, succeeded: 0));
    expect(note, contains('已取消'));
    expect(note, contains('一题都没动'));
    expect(note, isNot(contains('停止')));
  });

  test('取消优先于「没识别到题目」', () {
    expect(
      answerNoteOf(_result(
        canceled: true,
        total: 0,
        succeeded: 0,
        questions: const <QuestionSnapshot>[],
      )),
      contains('已取消'),
    );
  });

  test('没识别到题目：单题与整卷说两种话', () {
    expect(
      answerNoteOf(_result(
        total: 0,
        succeeded: 0,
        questions: const <QuestionSnapshot>[],
        singleMode: true,
      )),
      contains('单题答题页'),
    );
    expect(
      answerNoteOf(_result(
        total: 0,
        succeeded: 0,
        questions: const <QuestionSnapshot>[],
        singleMode: false,
      )),
      contains('整卷预览页'),
    );
  });

  test('停止：报已填多少 / 共多少', () {
    final String note = answerNoteOf(_result(
      stopped: true,
      total: 5,
      succeeded: 2,
      pending: 1,
    ));
    expect(note, contains('已停止'));
    expect(note, contains('已填 3/5'));
  });

  test('部分题没填上：报已填几题、失败几题，不冒充「已填完」', () {
    // 真机 2026-12-05：假模型回垃圾、题库没命中，汇总条「失败 2」，提示行却是「已填完」。
    final String note = answerNoteOf(_result(
      total: 7,
      succeeded: 4,
      pending: 1,
    ));
    expect(note, contains('已填 5/7'));
    expect(note, contains('2 题没填上'));
    expect(note, contains('逐题列表'));
    expect(note, isNot(contains('已填完')));
  });

  test('一题都没填上：不写「0/3」，直接说全失败', () {
    final String note = answerNoteOf(_result(
      total: 3,
      succeeded: 0,
    ));
    expect(note, contains('一题都没填上'));
    expect(note, contains('3 题失败'));
  });

  test('全部填完且无错误', () {
    expect(answerNoteOf(_result()), contains('已填完'));
  });

  test('有填写错误：报条数，指向逐题列表', () {
    final String note = answerNoteOf(_result(fillErrors: const <String>['a', 'b']));
    expect(note, contains('2 条'));
    expect(note, contains('逐题列表'));
  });
}
