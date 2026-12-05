import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_walk.dart';

/// 最小假桥：只有题号会动，`prevSingle` / `nextSingle` 立刻生效
/// （真机是整页跳转，靠轮询看到新页；这里省掉那层，专测翻页逻辑本身）。
class _WalkBridge implements SingleQuestionBridge {
  _WalkBridge({required this.total, required this.current, this.onPrev});

  int current;
  final int total;

  /// 返回 false 模拟「页面上没有上一题」。
  final bool Function(int from)? onPrev;

  int prevCalls = 0;
  int nextCalls = 0;

  String _json() => jsonEncode(<String, Object?>{
        'current': current,
        'total': total,
        'url': 'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/doHomeWork',
        'questions': <Map<String, Object?>>[
          <String, Object?>{
            'index': current,
            'qid': 'q$current',
            'scope': '',
            'type': '单选题',
            'stem': '题干 $current',
            'options': <Map<String, String>>[
              <String, String>{'letter': 'A', 'text': '选项A'},
            ],
            'images': <String>[],
          },
        ],
      });

  @override
  Future<String?> currentUrl() async =>
      'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/doHomeWork';

  @override
  Future<String?> extractSingle() async => _json();

  @override
  Future<String?> prevSingle() async {
    prevCalls++;
    final bool can = current > 1 && (onPrev?.call(current) ?? true);
    if (can) current--;
    return jsonEncode(<String, Object?>{'changed': can, 'fired': can});
  }

  @override
  Future<String?> nextSingle() async {
    nextCalls++;
    final bool can = current < total;
    if (can) current++;
    return jsonEncode(<String, Object?>{'changed': can, 'fired': can});
  }

  @override
  Future<String?> fillSingle(Map<String, Object?> payload) async =>
      '{"ok":true}';

  @override
  Future<String?> jumpByAnswerCard({
    required int current,
    required int total,
    required List<int> answered,
  }) async =>
      '{"ok":true}';
}

void main() {
  test('往前翻到第 1 题：页数与停下的题号都对', () async {
    final _WalkBridge b = _WalkBridge(total: 49, current: 49);
    final List<int> seen = <int>[];
    final WalkResult r = await walkToNumber(
        bridge: b, target: 1, onStep: seen.add);

    expect(r.ok, isTrue);
    expect(r.reason, isNull);
    expect(r.steps, 48);
    expect(r.stoppedAt, 1);
    expect(b.prevCalls, 48);
    expect(seen.first, 48);
    expect(seen.last, 1);
    expect(seen.length, 48);
  });

  test('目标在背后就往后翻', () async {
    final _WalkBridge b = _WalkBridge(total: 49, current: 5);
    final WalkResult r = await walkToNumber(bridge: b, target: 8, pollGap: Duration.zero, retryDelay: Duration.zero);

    expect(r.ok, isTrue);
    expect(r.steps, 3);
    expect(r.stoppedAt, 8);
    expect(b.nextCalls, 3);
    expect(b.prevCalls, 0);
  });

  test('已经在目标页就不动页面', () async {
    final _WalkBridge b = _WalkBridge(total: 49, current: 7);
    final WalkResult r = await walkToNumber(bridge: b, target: 7, pollGap: Duration.zero, retryDelay: Duration.zero);

    expect(r.ok, isTrue);
    expect(r.steps, 0);
    expect(b.prevCalls, 0);
    expect(b.nextCalls, 0);
  });

  test('页面上没有「上一题」就如实停下，不死循环', () async {
    final _WalkBridge b = _WalkBridge(
        total: 49, current: 10, onPrev: (int from) => from > 5);
    final WalkResult r = await walkToNumber(bridge: b, target: 1, pollGap: Duration.zero, retryDelay: Duration.zero);

    expect(r.ok, isFalse);
    expect(r.reason, '没找到「上一题」');
    expect(r.stoppedAt, 5);
    // 失败后还会重试 3 次才放弃，避免「刚加载完还没渲染」误判。
    expect(b.prevCalls, 8);
  });

  test('停止信号一到就收手，已翻的页照样计数', () async {
    final _WalkBridge b = _WalkBridge(total: 49, current: 49);
    final WalkResult r = await walkToNumber(
      bridge: b,
      target: 1,
      stop: () => b.prevCalls >= 3,
      pollGap: Duration.zero, retryDelay: Duration.zero,
    );

    expect(r.reason, '已停止');
    expect(r.steps, 3);
    expect(r.stoppedAt, 46);
  });

  test('步数用尽如实说明停在哪一题', () async {
    final _WalkBridge b = _WalkBridge(total: 49, current: 49);
    final WalkResult r =
        await walkToNumber(
        bridge: b, target: 1, maxSteps: 4, pollGap: Duration.zero, retryDelay: Duration.zero);

    expect(r.ok, isFalse);
    expect(r.reason, '步数用尽（停在第 45 题）');
    expect(r.stoppedAt, 45);
  });

  test('读不到题号就立刻返回，不硬翻', () async {
    final _WalkBridge b = _WalkBridge(total: 0, current: 0);
    final WalkResult r = await walkToNumber(bridge: b, target: 1, pollGap: Duration.zero, retryDelay: Duration.zero);

    expect(r.ok, isFalse);
    expect(r.reason, '没读到当前题号');
    expect(b.prevCalls, 0);
  });
}
