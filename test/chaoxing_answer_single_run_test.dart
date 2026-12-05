import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_controller.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_parse.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_single.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_single_io.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_solver.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';

import 'chaoxing_single_run_harness.dart';

void main() {
  test('单题跑通 3 页：进度、填写顺序、汇总', () async {
    final FakeSingleBridge bridge = FakeSingleBridge(pages: threePages());
    final List<String> progress = <String>[];
    final AnswerRunResult result = await runSingleSession(
      bridge: bridge,
      solver: AnswerSolver(bank: bankHit),
      stop: RunStopSignal(),
      clock: DateTime.now,
      onProgress: (int d, int t) => progress.add('$d/$t'),
    );
    expect(result.singleMode, isTrue);
    expect(result.summary.total, 3);
    expect(result.summary.succeeded, 3);
    expect(result.summary.failed, 0);
    expect(bridge.nextCalls, 2);
    expect(bridge.cardCalls, 0);
    expect(progress, <String>['0/3', '1/3', '2/3', '3/3']);
    expect(bridge.fills.map((Map<String, Object?> p) => p['qid']),
        <String>['q1', 'q2', 'q3']);
  });

  test('「下一题」不前进：改用答题卡跳到未答题', () async {
    final FakeSingleBridge bridge = FakeSingleBridge(
      pages: threePages(),
      nextChangedAt: (int call) => call != 2,
    );
    final AnswerRunResult result = await runSingleWith(bridge);
    expect(bridge.cardCalls, 1);
    expect(bridge.cardAnswered.single, <int>[1, 2]);
    expect(result.summary.succeeded, 3);
    expect(result.summary.failed, 0);
  });

  test('停止：已答的保留，未答的计入失败并给出题号原因', () async {
    final FakeSingleBridge bridge = FakeSingleBridge(pages: threePages());
    final RunStopSignal stop = RunStopSignal();
    final Future<AnswerRunResult> running = runSingleSession(
      bridge: bridge,
      solver: AnswerSolver(bank: (QuestionSnapshot q) async {
        if (q.qid == 'q2') await Completer<QuestionAnswer?>().future;
        return bankHit(q);
      }),
      stop: stop,
      clock: DateTime.now,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    stop.stop();
    final AnswerRunResult result =
        await running.timeout(const Duration(seconds: 2));
    expect(result.stopped, isTrue);
    expect(result.summary.succeeded, 1);
    expect(result.summary.failed, 2);
    expect(result.fillErrors.any((String e) => e.contains('已停止')), isTrue);
  });

  test('填写失败：保留答案，题号+原因进失败汇总，仍继续下一题', () async {
    final FakeSingleBridge bridge = FakeSingleBridge(
      pages: threePages(),
      failFillQids: const <String>{'q2'},
    );
    final AnswerRunResult result = await runSingleWith(bridge);
    expect(result.summary.succeeded, 2);
    expect(result.summary.failed, 1);
    expect(
        result.fillErrors
            .any((String e) => e.contains('第 2 题：填写失败')),
        isTrue);
    expect(bridge.fills.length, 3);
  });

  test('进度文本解析失败：仍按「下一题」继续，不把第一页当全部', () async {
    final FakeSingleBridge bridge = FakeSingleBridge(pages: <String>[
      pageJson(0, 0, 'q1', '1. 题干一'),
      pageJson(0, 0, 'q2', '2. 题干二'),
      pageJson(0, 0, 'q3', '3. 题干三'),
    ]);
    final AnswerRunResult result = await runSingleWith(bridge);
    expect(bridge.fills.map((Map<String, Object?> p) => p['qid']),
        <String>['q1', 'q2', 'q3']);
    expect(result.summary.total, 3);
    expect(result.summary.succeeded, 3);
  });

  test('跳转不生效：轮询到超时返回 null，不把旧页当新页', () async {
    final FakeSingleBridge bridge = FakeSingleBridge(pages: threePages());
    final SinglePageData page = parseSinglePage(threePages().first)!;
    final SinglePageData? next = await waitForPageChange(
      bridge: bridge,
      stop: RunStopSignal(),
      from: page,
      timeout: const Duration(milliseconds: 60),
    );
    expect(next, isNull);
  });

  test('题号倒退不算前进（误点「上一题」后不许来回翻）', () async {
    final FakeSingleBridge bridge =
        FakeSingleBridge(pages: <String>[pageJson(1, 3, 'q1', '1. 题干一')]);
    final SinglePageData from = parseSinglePage(pageJson(2, 3, 'q2', '2. 题干二'))!;
    final SinglePageData? next = await waitForPageChange(
      bridge: bridge,
      stop: RunStopSignal(),
      from: from,
      timeout: const Duration(milliseconds: 80),
    );
    expect(next, isNull);
  });

  test('控制器按 URL 分流：doHomeWork 走单题，旧壳页仍走整卷', () async {
    final FakeSingleBridge single = FakeSingleBridge(
      pages: <String>[pageJson(1, 1, 'q1', '1. 题干一')],
    );
    final AnswerRunResult a =
        await AnswerController(bridge: single, bank: bankHit).run();
    expect(a.singleMode, isTrue);

    final FakeSingleBridge whole = FakeSingleBridge(
      pages: <String>['[]'],
      url: 'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/task-work',
      wholeJson: jsonEncode(<Map<String, Object?>>[
        <String, Object?>{
          'index': 1,
          'qid': 'w1',
          'type': '单选题',
          'stem': '整卷题干',
          'options': <Map<String, String>>[
            <String, String>{'letter': 'A', 'text': '选项A'},
          ],
        },
      ]),
    );
    final AnswerRunResult b =
        await AnswerController(bridge: whole, bank: bankHit).run();
    expect(b.singleMode, isFalse);
    expect(b.questions.length, 1);
    expect(whole.fills, isEmpty);
  });
}
