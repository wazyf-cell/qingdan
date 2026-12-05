/// 求解途中停止：整卷与预取两条链都必须「不摆预览、一题都不动」。
///
/// 从 `chaoxing_answer_pause_test.dart` 拆出来（那边 +这一组到了 360 行）。
/// 2026-12-05 真机：求解途中按停止，预览仍然弹出；点「确认填写」后
/// 填写循环被停止信号在第一题拦下 → 0/7 全失败。预览只能确认，
/// 而确认注定什么都不填，这种「假选项」不能再给用户。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';

import 'package:qingdan/features/chaoxing/chaoxing_answer_paper_run.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_prefetch_run.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_preview.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_pool.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_solver.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

import 'chaoxing_prefetch_harness.dart' as pf;
import 'chaoxing_single_run_harness.dart';

/// 等到 [cond] 成立或超时；预取链路读题要轮询，固定 sleep 是在赌它。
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
  group('求解途中停止：不摆预览、页面不动', () {
    AnswerSolver slowSolver(Completer<void> hold, void Function() started) =>
        AnswerSolver(
          bank: (QuestionSnapshot q) async {
            started();
            await hold.future;
            return QuestionAnswer(
              index: q.index,
              qid: q.qid,
              letters: const <String>['A'],
              blanks: const <String>[],
              confidence: 0.9,
            );
          },
        );

    test('整卷链路：停止后不调 beforeFill，一题都不填', () async {
      final Completer<void> hold = Completer<void>();
      bool started = false;
      bool asked = false;
      final _PaperBridge bridge =
          _PaperBridge(pages: threePages(), wholeJson: _paperJson());
      final RunStopSignal stop = RunStopSignal();
      final Future<AnswerRunResult> run = runPaperSession(
        bridge: bridge,
        solver: slowSolver(hold, () => started = true),
        stop: stop,
        clock: () => DateTime(2026, 12, 1),
        pool: SolvePool(limit: 2),
        beforeFill: (PaperPreview p) async {
          asked = true;
          return true;
        },
      );

      await _waitFor(() => started);
      stop.stop();
      hold.complete();
      final AnswerRunResult r =
          await run.timeout(const Duration(seconds: 3));

      expect(asked, isFalse, reason: '停止后不能再摆预览让人确认');
      expect(r.stopped, isTrue);
      expect(r.canceled, isFalse, reason: '停止不是取消');
      expect(bridge.fills, isEmpty, reason: '停止就是一题都不动页面');
      expect(r.summary.succeeded, 0);
      expect(r.summary.failed, r.summary.total);
    });

    test('预取链路：停止后不回第 1 题，一题都不填', () async {
      final Completer<void> hold = Completer<void>();
      bool started = false;
      bool asked = false;
      final pf.FakePrefetchBridge bridge = pf.FakePrefetchBridge(pages: <String>[
        pf.pageJson(1, 2),
        pf.pageJson(2, 2),
      ]);
      final RunStopSignal stop = RunStopSignal();
      final Future<AnswerRunResult?> run = runPrefetchSession(
        bridge: bridge,
        solver: slowSolver(hold, () => started = true),
        stop: stop,
        clock: () => DateTime(2026, 12, 1),
        beforeFill: (PaperPreview p) async {
          asked = true;
          return true;
        },
      );

      await _waitFor(() => started);
      final int loadsBefore = bridge.loads.length;
      stop.stop();
      hold.complete();
      final AnswerRunResult? r =
          await run.timeout(const Duration(seconds: 3));

      expect(r, isNotNull);
      expect(asked, isFalse);
      expect(r!.stopped, isTrue);
      expect(r.canceled, isFalse);
      expect(bridge.fills, isEmpty);
      expect(bridge.loads.length, loadsBefore,
          reason: '停止后连「回第 1 题」的翻页都不做');
      expect(r.summary.succeeded, 0);
      expect(r.summary.failed, r.summary.total);
    });
  });
}
