/// 暂停闸门（M7.5 Q3）：只停在「一题答完」的边界，绝不停在填一半的地方。
///
/// 为什么值得单测：
/// 1. `PauseGate` 之前没有任何直接测试，而它的失败模式很难在真机上定位——
///    要么「点了暂停还在往下填」（闸门被绕过），要么「点了继续不动」（wait
///    的 Completer 没人唤醒）。两种都表现为「按钮好像坏了」。
/// 2. 暂停与停止必须能同时生效：暂停中按停止要立刻退出，不能卡死在闸门上。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/features/chaoxing/chaoxing_answer_pool.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_paper_run.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_prefetch_run.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_single.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_solver.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

// 两个夹具都导出了 `pageJson`：预取那份加前缀，避免名字打架。
import 'chaoxing_prefetch_harness.dart' as pf;
import 'chaoxing_single_run_harness.dart';

/// 让事件循环转几圈，等循环跑到闸门前。
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 30));

/// 等到 [cond] 成立或超时。预取链路的读题阶段要轮询（180ms 一轮），
/// 固定 sleep 不是等它，而是在赌它——用条件等待才不会偶发。
Future<void> _waitFor(bool Function() cond,
    {Duration timeout = const Duration(seconds: 5)}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (!cond() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// 整卷页的假桥：`FakeSingleBridge` 已有提取，补一个会记账的 `fillOne`。
class _PaperBridge extends FakeSingleBridge {
  _PaperBridge({required super.pages, required super.wholeJson});

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async {
    fills.add(payload);
    return '{"ok":true,"detail":"ok"}';
  }
}

/// 两题的整卷提取结果（`kExtractQuestionsJs` 的返回形状）。
String _paperJson() => jsonEncode(<Object?>[
      <String, Object?>{
        'index': 1,
        'qid': 'q1',
        'scope': '',
        'type': '单选题',
        'stem': '整卷题干一',
        'options': <Object?>[
          <String, Object?>{'letter': 'A', 'text': '甲'},
          <String, Object?>{'letter': 'B', 'text': '乙'},
        ],
      },
      <String, Object?>{
        'index': 2,
        'qid': 'q2',
        'scope': '',
        'type': '单选题',
        'stem': '整卷题干二',
        'options': <Object?>[
          <String, Object?>{'letter': 'A', 'text': '甲'},
          <String, Object?>{'letter': 'B', 'text': '乙'},
        ],
      },
    ]);

void main() {
  group('PauseGate 本身', () {
    test('没暂停时 wait 立刻返回', () async {
      final PauseGate gate = PauseGate();
      expect(gate.paused, isFalse);
      await gate.wait().timeout(const Duration(seconds: 1));
    });

    test('暂停后 wait 挂起，resume 放行所有等待者', () async {
      final PauseGate gate = PauseGate()..pause();
      expect(gate.paused, isTrue);
      bool a = false;
      bool b = false;
      final Future<void> wa = gate.wait().then((_) => a = true);
      final Future<void> wb = gate.wait().then((_) => b = true);
      await _settle();
      expect(a, isFalse);
      expect(b, isFalse);
      gate.resume();
      await wa;
      await wb;
      expect(a, isTrue);
      expect(b, isTrue);
      expect(gate.paused, isFalse);
    });

    test('没暂停时 resume 是空操作（不会误唤醒或改状态）', () async {
      final PauseGate gate = PauseGate();
      gate.resume();
      expect(gate.paused, isFalse);
      await gate.wait().timeout(const Duration(seconds: 1));
    });
  });

  group('单题链路停在题与题之间', () {
    test('暂停后只填完当前题就停住，继续后接着往下填', () async {
      final FakeSingleBridge bridge = FakeSingleBridge(pages: threePages());
      final PauseGate gate = PauseGate()..pause();
      final Future<AnswerRunResult> run = runSingleSession(
        bridge: bridge,
        solver: AnswerSolver(bank: bankHit),
        stop: RunStopSignal(),
        clock: DateTime.now,
        gate: gate,
      );

      await _settle();
      // 第 1 题已经填完，但没有翻页：这正是「绝不停在填一半」的边界。
      expect(bridge.fills.map((Map<String, Object?> p) => p['qid']),
          <String>['q1']);
      expect(bridge.nextCalls, 0);
      expect(bridge.cardCalls, 0);

      gate.resume();
      final AnswerRunResult result = await run;
      expect(bridge.fills.map((Map<String, Object?> p) => p['qid']),
          <String>['q1', 'q2', 'q3']);
      expect(result.summary.succeeded, 3);
      expect(result.stopped, isFalse);
    });

    test('暂停中按停止：立刻退出，不卡在闸门上', () async {
      final FakeSingleBridge bridge = FakeSingleBridge(pages: threePages());
      final PauseGate gate = PauseGate()..pause();
      final RunStopSignal stop = RunStopSignal();
      final Future<AnswerRunResult> run = runSingleSession(
        bridge: bridge,
        solver: AnswerSolver(bank: bankHit),
        stop: stop,
        clock: DateTime.now,
        gate: gate,
      );

      await _settle();
      expect(bridge.fills.length, 1);

      stop.stop();
      final AnswerRunResult result = await run.timeout(const Duration(seconds: 2));
      expect(result.stopped, isTrue);
      expect(bridge.fills.length, 1);
      expect(bridge.nextCalls, 0);
    });

    test('暂停期间不发起新的求解（不会偷偷把后面的题算完）', () async {
      int solved = 0;
      final FakeSingleBridge bridge = FakeSingleBridge(pages: threePages());
      final PauseGate gate = PauseGate()..pause();
      final Future<AnswerRunResult> run = runSingleSession(
        bridge: bridge,
        solver: AnswerSolver(
          bank: (q) async {
            solved++;
            return bankHit(q);
          },
        ),
        stop: RunStopSignal(),
        clock: DateTime.now,
        gate: gate,
      );

      await _settle();
      expect(solved, 1);

      gate.resume();
      await run;
      expect(solved, 3);
    });
  });

  group('预取链路停在题与题之间', () {
    test('暂停后只填完当前题，继续后接着往下填', () async {
      final pf.FakePrefetchBridge bridge =
          pf.FakePrefetchBridge(pages: <String>[
        pf.pageJson(1, 3),
        pf.pageJson(2, 3),
        pf.pageJson(3, 3),
      ]);
      final PauseGate gate = PauseGate()..pause();
      final Future<AnswerRunResult?> run = runPrefetchSession(
        bridge: bridge,
        solver: pf.bankSolver(),
        stop: RunStopSignal(),
        clock: () => DateTime(2026, 12, 1),
        gate: gate,
      );

      // 读题 + 问答案都可能要几轮轮询，按条件等第一题真的填进去。
      await _waitFor(() => bridge.fills.isNotEmpty);
      expect(bridge.fills.map((Map<String, Object?> p) => p['qid']),
          <String>['q1'], reason: '暂停中不该填到第二题');
      expect(bridge.nextCalls, 0, reason: '暂停就是「不翻下一题」');

      gate.resume();
      final AnswerRunResult? r = await run;
      expect(r, isNotNull);
      expect(r!.summary.succeeded, 3);
      expect(bridge.fills.map((Map<String, Object?> p) => p['qid']),
          <String>['q1', 'q2', 'q3']);
    });
  });

  group('整卷链路停在题与题之间', () {
    test('暂停后只填完当前题，继续后接着往下填', () async {
      final _PaperBridge bridge =
          _PaperBridge(pages: threePages(), wholeJson: _paperJson());
      final PauseGate gate = PauseGate()..pause();
      final Future<AnswerRunResult> run = runPaperSession(
        bridge: bridge,
        solver: AnswerSolver(bank: bankHit),
        stop: RunStopSignal(),
        clock: () => DateTime(2026, 12, 1),
        pool: SolvePool(limit: 2),
        gate: gate,
      );

      await _waitFor(() => bridge.fills.isNotEmpty);
      expect(bridge.fills.map((Map<String, Object?> p) => p['qid']),
          <String>['q1'], reason: '整卷链路也是串行填，暂停只停在两题之间');

      gate.resume();
      final AnswerRunResult r = await run;
      expect(r.summary.total, 2);
      expect(r.summary.succeeded, 2);
      expect(bridge.fills.map((Map<String, Object?> p) => p['qid']),
          <String>['q1', 'q2']);
    });

    test('整卷链路暂停中按停止：已填的保留，没填的记未填写', () async {
      final _PaperBridge bridge =
          _PaperBridge(pages: threePages(), wholeJson: _paperJson());
      final PauseGate gate = PauseGate()..pause();
      final RunStopSignal stop = RunStopSignal();
      final Future<AnswerRunResult> run = runPaperSession(
        bridge: bridge,
        solver: AnswerSolver(bank: bankHit),
        stop: stop,
        clock: () => DateTime(2026, 12, 1),
        pool: SolvePool(limit: 2),
        gate: gate,
      );

      await _waitFor(() => bridge.fills.isNotEmpty);
      stop.stop();
      final AnswerRunResult r =
          await run.timeout(const Duration(seconds: 3));
      expect(r.stopped, isTrue);
      expect(bridge.fills.length, 1);
    });
  });
}
