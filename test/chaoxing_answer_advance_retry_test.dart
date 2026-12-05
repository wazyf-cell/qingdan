/// 「下一题」空转的补偿（2026-12-02 HONOR 真机）：单题链路里翻页失败要重试。
///
/// 真机那一轮：第 5 题没识别出选项（没有答案），第 13 题点「下一题」页面没动、
/// 答题卡也没换页，于是整轮停在第 14 题，第 14–49 题全部记成「未作答」。
/// 「下一题」是页面自己 `submitForm(true, cb)` 存盘成功后才跳的，弱网或服务端
/// 慢一拍就会空转一次——单次卡住不该等于整卷中断。
///
/// 这里钉三件事：
/// 1. 第一轮 下一题 / 答题卡 都不动，第二轮成了就继续（不中断）；
/// 2. 停手信号优先生效（暂停/停止时不再重试）；
/// 3. 重试次数有上限，不会无限点。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_single_io.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

import 'chaoxing_single_run_harness.dart' show pageJson;

/// 可控的翻页桥：前 [failNext] 次「下一题」、前 [failCard] 次「答题卡」都
/// 返回 changed=false（页面没动），之后每次前进一题。
class _FlakyBridge implements SingleQuestionBridge {
  _FlakyBridge({this.failNext = 0, this.failCard = 0});

  final int failNext;
  final int failCard;
  int nextCalls = 0;
  int cardCalls = 0;
  int page = 1;

  @override
  Future<String?> currentUrl() async => 'https://example.test/work';

  @override
  Future<String?> extractSingle() async =>
      pageJson(page, 5, 'q$page', '第 $page 题题干');

  @override
  Future<String?> fillSingle(Map<String, Object?> payload) async =>
      '{"ok":true,"detail":"ok"}';

  @override
  Future<String?> nextSingle() async {
    nextCalls++;
    if (nextCalls <= failNext) {
      return jsonEncode(<String, Object?>{
        'changed': false,
        'fired': true,
        'detail': '点了但页面没动',
      });
    }
    page++;
    return jsonEncode(<String, Object?>{'changed': true, 'fired': true});
  }

  @override
  Future<String?> jumpByAnswerCard({
    required int current,
    required int total,
    required List<int> answered,
  }) async {
    cardCalls++;
    if (cardCalls <= failCard) {
      return jsonEncode(<String, Object?>{'changed': false, 'picked': 0});
    }
    page++;
    return jsonEncode(<String, Object?>{'changed': true, 'picked': current + 1});
  }

  @override
  Future<String?> prevSingle() async => '{"changed":false}';
}

SinglePageData _page(int n) => SinglePageData(
      current: n,
      total: 5,
      questions: <QuestionSnapshot>[
        QuestionSnapshot(
          index: n,
          qid: 'q$n',
          type: AnswerQuestionType.single,
          stem: '第 $n 题题干',
          options: const <AnswerOption>[],
        ),
      ],
    );

void main() {
  test('第一轮下一题与答题卡都没动：重试后照常前进', () async {
    final _FlakyBridge bridge = _FlakyBridge(failNext: 1, failCard: 1);

    final SinglePageData? next = await advanceSingle(
      bridge: bridge,
      stop: RunStopSignal(),
      page: _page(1),
      answered: <int>[1],
      total: 5,
    );

    expect(next, isNotNull, reason: '空转一次就认输，整卷会从这里断掉');
    expect(next!.current, 2);
    expect(bridge.nextCalls, 2, reason: '第二轮才点成');
    expect(bridge.cardCalls, 1, reason: '第二轮「下一题」成了就不必再开答题卡');
  });

  test('已停止：不再重试，直接返回 null', () async {
    final _FlakyBridge bridge = _FlakyBridge(failNext: 99, failCard: 99);
    final RunStopSignal stop = RunStopSignal()..stop();

    final SinglePageData? next = await advanceSingle(
      bridge: bridge,
      stop: stop,
      page: _page(1),
      answered: <int>[1],
      total: 5,
    );

    expect(next, isNull);
    expect(bridge.nextCalls, 0, reason: '停止后一次都不该再点');
  });

  test('一直不动：重试有上限，不会无限点', () async {
    final _FlakyBridge bridge = _FlakyBridge(failNext: 999, failCard: 999);

    final SinglePageData? next = await advanceSingle(
      bridge: bridge,
      stop: RunStopSignal(),
      page: _page(1),
      answered: <int>[1],
      total: 5,
    );

    expect(next, isNull);
    expect(bridge.nextCalls, kAdvanceTries);
    expect(bridge.cardCalls, kAdvanceTries);
  });
}
