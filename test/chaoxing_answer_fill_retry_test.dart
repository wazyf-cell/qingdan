/// 「填写失败：页面无响应」的重试（2026-12-02 HONOR 真机）。
///
/// 那一轮 49 题里 11 题栽在这条：第 27–29、41–45、47–48 题，成段出现。
/// 原因是 `evaluateJavascript` 正好落在页面跳转/脚本注入的空档里返回 null，
/// 页面本身没坏——重试一次就上。
///
/// 这里钉四件事：
/// 1. 无响应 → 重试，第二次成了就算成功；
/// 2. 页面自己报的失败（点击后没选中）不重试，重试也一样；
/// 3. 一直无响应时有上限，不会无限点；
/// 4. 重试前发现页面已经换到别的题 → 立刻收手，绝不把答案填到下一题。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_single_io.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

import 'chaoxing_single_run_harness.dart' show pageJson;

/// 可控的填题桥：`answers` 决定第 n 次 fillSingle 的返回。
class _FillBridge implements SingleQuestionBridge {
  _FillBridge({this.answers = const <String?>[], this.pageQid = 'q1'});

  /// 依次消费；用完之后一直返回最后一个。
  final List<String?> answers;

  /// `extractSingle` 当前报的题（用来验「页面换走了就别再填」）。
  String pageQid;
  int fillCalls = 0;
  int extractCalls = 0;

  @override
  Future<String?> currentUrl() async => 'https://example.test/work';

  @override
  Future<String?> extractSingle() async {
    extractCalls++;
    return pageJson(1, 5, pageQid, '第 1 题题干');
  }

  @override
  Future<String?> fillSingle(Map<String, Object?> payload) async {
    fillCalls++;
    if (answers.isEmpty) return null;
    final int i = fillCalls - 1;
    return answers[i < answers.length ? i : answers.length - 1];
  }

  @override
  Future<String?> nextSingle() async => '{"changed":false}';

  @override
  Future<String?> jumpByAnswerCard({
    required int current,
    required int total,
    required List<int> answered,
  }) async =>
      '{"changed":false,"picked":0}';

  @override
  Future<String?> prevSingle() async => '{"changed":false}';
}

const QuestionSnapshot _q = QuestionSnapshot(
  index: 1,
  qid: 'q1',
  type: AnswerQuestionType.single,
  stem: '第 1 题题干',
  options: <AnswerOption>[],
);

const QuestionAnswer _a = QuestionAnswer(
  index: 1,
  qid: 'q1',
  letters: <String>['A'],
  blanks: <String>[],
  confidence: 1,
);

String _ok() => jsonEncode(<String, Object?>{'ok': true, 'detail': '已选 A'});

String _bad(String why) =>
    jsonEncode(<String, Object?>{'ok': false, 'detail': why});

void main() {
  test('第一次无响应、第二次成功：只多填一次', () async {
    final _FillBridge bridge = _FillBridge(
      answers: <String?>[null, _ok()],
    );
    final String? err = await fillSingle(
      bridge,
      _q,
      _a,
      essay: false,
    );
    expect(err, isNull, reason: '一次空响应不该记成失败');
    expect(bridge.fillCalls, 2);
  });

  test('页面自己报的失败不重试：重试也一样', () async {
    final _FillBridge bridge = _FillBridge(
      answers: <String?>[_bad('点击后选中「无」，目标 A')],
    );
    final String? err = await fillSingle(bridge, _q, _a, essay: false);
    expect(err, contains('点击后选中'));
    expect(bridge.fillCalls, 1, reason: '明确失败重试也变不出答案');
  });

  test('一直无响应：重试有上限', () async {
    final _FillBridge bridge = _FillBridge(answers: <String?>[null]);
    final String? err = await fillSingle(bridge, _q, _a, essay: false);
    expect(err, contains('页面无响应'));
    expect(bridge.fillCalls, kFillTries);
  });

  test('页面已经换到别的题：不再填第二下', () async {
    final _FillBridge bridge =
        _FillBridge(answers: <String?>[null], pageQid: 'q2');
    final String? err = await fillSingle(bridge, _q, _a, essay: false);
    expect(err, contains('页面无响应'));
    expect(bridge.fillCalls, 1,
        reason: '页面换走了还填，就是把第 1 题的答案写到第 2 题上');
    expect(bridge.extractCalls, 1);
  });
}
