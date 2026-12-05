import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_prefetch_run.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

import 'chaoxing_prefetch_harness.dart';

void main() {
  group('runPrefetchSession', () {
    test('三题一套：读 → 问 → 回填，答案与汇总都对', () async {
      final FakePrefetchBridge bridge = FakePrefetchBridge(pages: <String>[
        pageJson(1, 3),
        pageJson(2, 3),
        pageJson(3, 3),
      ]);
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: RunStopSignal(),
        clock: () => DateTime(2026, 12, 1),
      );
      expect(r, isNotNull);
      expect(r!.summary.total, 3);
      expect(r.summary.succeeded, 3);
      expect(r.summary.failed, 0);
      expect(r.fillErrors, isEmpty);
      expect(r.stopped, isFalse);
      expect(r.singleMode, isTrue);
      expect(r.questions.length, 3);
      // 预取顺序：0,1,2，然后回填前回到第 1 题。
      expect(bridge.loads.take(3).toList(), <int>[0, 1, 2]);
      expect(bridge.loads[3], 0);
      expect(bridge.fills.length, 3);
      expect(bridge.fills.map((Map<String, Object?> p) => p['qid']).toList(),
          <String>['q1', 'q2', 'q3']);
      // 回填靠页面自己的「下一题」落库，不是 loadUrl 跳页。
      expect(bridge.nextCalls, 2);
    });

    test('读不到导航参数返回 null，让调用方退回逐页翻', () async {
      final FakePrefetchBridge bridge =
          FakePrefetchBridge(pages: <String>[pageJson(1, 1)], navJson: null);
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: RunStopSignal(),
        clock: DateTime.now,
      );
      expect(r, isNull);
      expect(bridge.loads, isEmpty);
    });

    test('总题数为 0 时也返回 null', () async {
      final FakePrefetchBridge bridge = FakePrefetchBridge(
        pages: <String>[pageJson(1, 1)],
        navJson: kNavJson.replaceAll('"total":3', '"total":0'),
      );
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: RunStopSignal(),
        clock: DateTime.now,
      );
      expect(r, isNull);
    });

    test('第 0 题就换不过去 → 返回 null', () async {
      final FakePrefetchBridge bridge = FakePrefetchBridge(
        pages: <String>[pageJson(1, 3), pageJson(2, 3), pageJson(3, 3)],
        failIndex: (int i) => i == 0,
      );
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: RunStopSignal(),
        clock: DateTime.now,
      );
      expect(r, isNull);
    });

    test('中途某页换不过去：只答已取到的，其余记未作答', () async {
      final FakePrefetchBridge bridge = FakePrefetchBridge(
        pages: <String>[pageJson(1, 3), pageJson(2, 3), pageJson(3, 3)],
        failIndex: (int i) => i == 2,
      );
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: RunStopSignal(),
        clock: DateTime.now,
      );
      expect(r, isNotNull);
      expect(r!.summary.total, 3);
      expect(r.summary.succeeded, 2);
      expect(r.summary.failed, 1);
      expect(r.fillErrors.join(), contains('第 3 题'));
      expect(r.answers.length, 3);
    });

    test('中间某页没识别到题：答案行仍与题一一对齐，不串位', () async {
      // 2026-12-05：识别失败页以前也往 answers 里塞一行，后面的答案整体错位，
      // 逐题明细按位置取快照会张冠李戴。现在按 `qid|scope` 记账、按题顺序铺。
      const String emptyPage = '{"current":2,"total":3,"questions":[]}';
      final FakePrefetchBridge bridge = FakePrefetchBridge(
        pages: <String>[pageJson(1, 3), emptyPage, pageJson(3, 3)],
      );
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: RunStopSignal(),
        clock: () => DateTime(2026, 12, 1),
      );
      expect(r, isNotNull);
      expect(r!.fillErrors.join(), contains('第 2 题'));
      expect(r.answers.length, r.questions.length);
      for (int i = 0; i < r.questions.length; i++) {
        expect(r.answers[i].index, r.questions[i].index,
            reason: '第 $i 行答案与快照必须同题');
        expect(r.answers[i].qid, r.questions[i].qid);
      }
      expect(r.summary.succeeded, 2);
      expect(r.summary.failed, 1);
    });

    test('翻页只空转一次：重试后继续，整卷不中断', () async {
      // 真机第 13 题就是这一次空转：`submitForm(true, cb)` 的存盘 ajax 慢一拍，
      // 页面没跳。以前一次失败就整卷停摆（第 14–49 题全记「未作答」）。
      final FakePrefetchBridge bridge = FakePrefetchBridge(
        pages: <String>[pageJson(1, 3), pageJson(2, 3), pageJson(3, 3)],
        failNextAt: (int call) => call == 1,
      );
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: RunStopSignal(),
        clock: DateTime.now,
      );
      expect(r, isNotNull);
      expect(r!.fillErrors, isEmpty, reason: '一次空转不该留下失败记录');
      expect(r.summary.succeeded, 3);
      expect(bridge.fills.length, 3);
    });

    test('翻页一直不动才记「无法前进」，不吞掉已有答案', () async {
      // 2026-12-02 之后「下一题」会重试（`advanceSingle`）——只空转一次不算
      // 失败。这条钉的是「重试完仍不动」：整卷在这里收尾，已答的答案不能丢。
      final FakePrefetchBridge bridge = FakePrefetchBridge(
        pages: <String>[pageJson(1, 3), pageJson(2, 3), pageJson(3, 3)],
        failNextAt: (int call) => true,
      );
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: RunStopSignal(),
        clock: DateTime.now,
      );
      expect(r, isNotNull);
      expect(r!.fillErrors.join(), contains('无法前进'));
      expect(r.summary.succeeded, 1);
      // 第一题填上了，后面两题没机会填。
      expect(bridge.fills.length, 1);
      // 没机会填的题不是模型答的：来源必须记「未命中」，否则汇总条写成「AI 2」
      // 跟逐题列表自相矛盾（2026-12-01 真机 8 秒超时那条路上踩到）。
      final List<QuestionAnswer> missed = r.answers
          .where((QuestionAnswer a) => a.isFailure)
          .toList();
      expect(missed.length, 2);
      expect(
          missed.every((QuestionAnswer a) => a.source == AnswerSourceKind.none),
          isTrue);
    });

    test('loadIndex 之后老页面还在应答也不会读错页', () async {
      final FakePrefetchBridge bridge = FakePrefetchBridge(
        pages: <String>[pageJson(1, 2), pageJson(2, 2)],
        navJson: kNavJson.replaceAll('"total":3', '"total":2'),
        extractCallsBeforeMatch: 2,
      );
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: RunStopSignal(),
        clock: DateTime.now,
      );
      expect(r, isNotNull);
      expect(r!.summary.total, 2);
      expect(r.summary.succeeded, 2);
      expect(bridge.fills.map((Map<String, Object?> p) => p['qid']).toList(),
          <String>['q1', 'q2']);
    });

    test('中途停止：已出的结果保留，其余记停止', () async {
      final FakePrefetchBridge bridge = FakePrefetchBridge(pages: <String>[
        pageJson(1, 3),
        pageJson(2, 3),
        pageJson(3, 3),
      ]);
      final RunStopSignal stop = RunStopSignal();
      // 预取第 2 页时按下停止。
      bridge.onLoad = (int i) {
        if (i == 1) stop.stop();
      };
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: stop,
        clock: DateTime.now,
      );
      expect(r, isNotNull);
      expect(r!.stopped, isTrue);
      expect(r.summary.total, 3);
      expect(r.summary.succeeded + r.summary.pending, lessThan(3));
      expect(r.fillErrors.join(), anyOf(contains('已停止'), isEmpty));
    });
  });
}
