/// 单题链路（`runSingleSession`）的共享夹具：假桥、三页题、只查题库的求解器。
///
/// 从 `chaoxing_answer_single_run_test.dart` 拆出来，一是那个文件过了 300 行，
/// 二是分流与导航两条测试都要用同一份假桥。
library;

import 'dart:convert';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_single.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_solver.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

/// 单题页假桥：按 [pages] 依次返回提取结果；整卷方法只用于「不进单题模式」的回归。
class FakeSingleBridge implements AnswerPageBridge, SingleQuestionBridge {
  FakeSingleBridge({
    required this.pages,
    this.url =
        'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/doHomeWork?x=1',
    this.failFillQids = const <String>{},
    this.nextChangedAt,
    this.wholeJson = '[]',
  });

  final List<String> pages;
  final String url;
  final Set<String> failFillQids;
  final bool Function(int call)? nextChangedAt;
  final String wholeJson;

  /// 当前停在第几页。真机语义：只有「下一题/答题卡」生效后才会换页，
  /// 提取本身不前进（前进靠轮询看到新页）。
  int cursor = 0;

  /// 模拟「跳转中」：置位后要连续两次提取才换成下一页，覆盖轮询的空窗。
  bool _jumping = false;
  int _pollsInJump = 0;

  int nextCalls = 0;
  int prevCalls = 0;
  int _jumpDir = 1;
  int cardCalls = 0;
  final List<Map<String, Object?>> fills = <Map<String, Object?>>[];
  final List<List<int>> cardAnswered = <List<int>>[];

  void _startJump({bool back = false}) {
    _jumping = true;
    _pollsInJump = 0;
    _jumpDir = back ? -1 : 1;
  }

  @override
  Future<String?> currentUrl() async => url;

  @override
  Future<String?> extractSingle() async {
    if (_jumping) {
      _pollsInJump++;
      if (_pollsInJump >= 2) {
        _jumping = false;
        final int next = cursor + _jumpDir;
        cursor = next < 0 ? 0 : (next > pages.length - 1 ? pages.length - 1 : next);
      }
    }
    return pages[cursor < pages.length ? cursor : pages.length - 1];
  }

  @override
  Future<String?> fillSingle(Map<String, Object?> payload) async {
    fills.add(payload);
    if (failFillQids.contains(payload['qid'])) {
      return '{"ok":false,"detail":"目标选项存在但未选中"}';
    }
    return '{"ok":true,"detail":"ok"}';
  }

  @override
  Future<String?> nextSingle() async {
    nextCalls++;
    // 最后一题点「下一题」页面不会动（真机是「已是最后一题」），这里按未前进返回。
    final bool atEnd = cursor >= pages.length - 1;
    final bool changed = !atEnd && (nextChangedAt?.call(nextCalls) ?? true);
    if (changed) _startJump();
    return jsonEncode(
        <String, Object?>{'changed': changed, 'fired': changed, 'detail': 'x'});
  }

  @override
  Future<String?> prevSingle() async {
    prevCalls++;
    final bool atStart = cursor <= 0;
    final bool changed = !atStart;
    if (changed) _startJump(back: true);
    return jsonEncode(
        <String, Object?>{'changed': changed, 'fired': changed, 'detail': 'x'});
  }

  @override
  Future<String?> jumpByAnswerCard({
    required int current,
    required int total,
    required List<int> answered,
  }) async {
    cardCalls++;
    cardAnswered.add(List<int>.of(answered));
    if (cursor >= pages.length - 1) {
      return jsonEncode(
          <String, Object?>{'changed': false, 'picked': 0, 'detail': '没有可跳的题'});
    }
    _startJump();
    return jsonEncode(
        <String, Object?>{'changed': true, 'picked': current + 1});
  }

  @override
  Future<String?> extract() async => wholeJson;

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async =>
      '{"ok":true,"detail":"ok"}';

  @override
  Future<String?> clearOne(String qid) async => '{"ok":true}';

  @override
  Future<void> reveal(String qid, {String scope = ''}) async {}
}

String pageJson(int current, int total, String qid, String stem) =>
    jsonEncode(<String, Object?>{
      'current': current,
      'total': total,
      'url': 'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/doHomeWork',
      'questions': <Map<String, Object?>>[
        <String, Object?>{
          'index': current,
          'qid': qid,
          'scope': '',
          'type': '单选题',
          'stem': stem,
          'options': <Map<String, String>>[
            <String, String>{'letter': 'A', 'text': '选项A'},
            <String, String>{'letter': 'B', 'text': '选项B'},
          ],
          'images': <String>[],
        },
      ],
    });

Future<QuestionAnswer?> bankHit(QuestionSnapshot q) async => QuestionAnswer(
      index: q.index,
      qid: q.qid,
      letters: const <String>['A'],
      blanks: const <String>[],
      confidence: 0.9,
      source: AnswerSourceKind.bank,
    );

Future<AnswerRunResult> runSingleWith(FakeSingleBridge bridge) => runSingleSession(
      bridge: bridge,
      solver: AnswerSolver(bank: bankHit),
      stop: RunStopSignal(),
      clock: DateTime.now,
    );

List<String> threePages() => <String>[
      pageJson(1, 3, 'q1', '1. 题干一'),
      pageJson(2, 3, 'q2', '2. 题干二'),
      pageJson(3, 3, 'q3', '3. 题干三'),
    ];

