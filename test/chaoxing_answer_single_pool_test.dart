// 单题链路（复合题同页多小题）的并发上限与失败隔离。
//
// 「最多 3 路」在这里也必须可量化：题库查询里记峰值，填写的先后顺序必须与
// 题序一致（填写是全局单把手，不许并发）。

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_pool.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_single.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_solver.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

/// 只实现单题链路用到的方法；整卷方法给空实现（本用例不会走）。
class _Bridge implements AnswerPageBridge, SingleQuestionBridge {
  _Bridge(this.pages);

  final List<String> pages;
  int cursor = 0;
  bool _jumping = false;
  int _polls = 0;
  final List<String> fills = <String>[];

  @override
  Future<String?> currentUrl() async =>
      'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/doHomeWork?x=1';

  @override
  Future<String?> extractSingle() async {
    if (_jumping) {
      _polls++;
      if (_polls >= 2) {
        _jumping = false;
        if (cursor < pages.length - 1) cursor++;
      }
    }
    return pages[cursor];
  }

  @override
  Future<String?> fillSingle(Map<String, Object?> payload) async {
    fills.add(payload['qid'].toString());
    return '{"ok":true}';
  }

  @override
  Future<String?> nextSingle() async {
    if (cursor >= pages.length - 1) {
      return '{"changed":false}';
    }
    _jumping = true;
    _polls = 0;
    return '{"changed":true}';
  }

  @override
  Future<String?> prevSingle() async => '{"changed":false}';

  @override
  Future<String?> jumpByAnswerCard({
    required int current,
    required int total,
    required List<int> answered,
  }) async =>
      '{"changed":false}';

  @override
  Future<String?> extract() async => '[]';

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async => '{"ok":true}';

  @override
  Future<String?> clearOne(String qid) async => '{"ok":true}';

  @override
  Future<void> reveal(String qid, {String scope = ''}) async {}
}

/// 一页里塞 [n] 个小题（复合题），题号都是 1、总题数 1。
String _compoundPage(int n) => jsonEncode(<String, Object?>{
      'current': 1,
      'total': 1,
      'questions': <Map<String, Object?>>[
        for (int i = 1; i <= n; i++)
          <String, Object?>{
            'index': 1,
            'qid': 'sub$i',
            'scope': 'scope$i',
            'type': '单选题',
            'stem': '第 $i 小题',
            'options': <Map<String, String>>[
              <String, String>{'letter': 'A', 'text': '甲'},
              <String, String>{'letter': 'B', 'text': '乙'},
            ],
            'images': <String>[],
          },
      ],
    });

void main() {
  test('同页 6 个小题：模型请求峰值 3 路，填写仍按题序串行', () async {
    final _Bridge bridge = _Bridge(<String>[_compoundPage(6)]);
    final SolvePool pool = SolvePool();
    int peak = 0;
    int inFlight = 0;

    Future<QuestionAnswer?> bank(QuestionSnapshot q) async {
      inFlight++;
      if (inFlight > peak) peak = inFlight;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      inFlight--;
      return QuestionAnswer(
        index: q.index,
        qid: q.qid,
        letters: const <String>['A'],
        blanks: const <String>[],
        confidence: 0.9,
        source: AnswerSourceKind.bank,
      );
    }

    final AnswerRunResult result = await runSingleSession(
      bridge: bridge,
      solver: AnswerSolver(bank: bank),
      stop: RunStopSignal(),
      clock: DateTime.now,
      pool: pool,
    );

    expect(peak, 3, reason: '同页 6 题也只能 3 路同时在飞');
    expect(pool.inFlight, 0, reason: '跑完槽位必须归还干净');
    expect(bridge.fills,
        <String>['sub1', 'sub2', 'sub3', 'sub4', 'sub5', 'sub6'],
        reason: '填写必须严格按题序，不能因为并发而乱序');
    expect(result.summary.succeeded, 1);
  });

  test('单题失败不拖累同页其他题：其余小题照常填写', () async {
    final _Bridge bridge = _Bridge(<String>[_compoundPage(3)]);

    Future<QuestionAnswer?> bank(QuestionSnapshot q) async {
      if (q.qid == 'sub2') {
        throw StateError('题库挂了');
      }
      return QuestionAnswer(
        index: q.index,
        qid: q.qid,
        letters: const <String>['A'],
        blanks: const <String>[],
        confidence: 0.9,
        source: AnswerSourceKind.bank,
      );
    }

    final AnswerRunResult result = await runSingleSession(
      bridge: bridge,
      solver: AnswerSolver(bank: bank),
      stop: RunStopSignal(),
      clock: DateTime.now,
      pool: SolvePool(),
    );

    // sub2 题库抛异常 → 没有 AI 兜底 → 该题失败；sub1 / sub3 照常填。
    expect(bridge.fills, <String>['sub1', 'sub3']);
    expect(result.fillErrors.any((String e) => e.contains('请求异常')),
        isTrue);
  });
}
