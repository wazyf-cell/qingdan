/// 题库查询链：并行上限、命中即停、单库超时、总预算、错误只报一次。
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_bank_chain.dart';

AnswerBankProfile _bank(String id) => AnswerBankProfile(
      id: id,
      name: id,
      url: 'http://127.0.0.1/$id',
    );

List<AnswerBankProfile> _banks(int n) =>
    <AnswerBankProfile>[for (int i = 1; i <= n; i++) _bank('b$i')];

const BankHit _hit = BankHit(question: '题干', answer: 'A');

Future<void> _tick([int ms = 10]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  test('没有题库：直接返回空结果，不发起查询', () async {
    int calls = 0;
    final BankChainResult r = await runBankChain(
      banks: const <AnswerBankProfile>[],
      query: (AnswerBankProfile p) async {
        calls++;
        return const BankLinkOutcome();
      },
    );
    expect(r.hasHit, isFalse);
    expect(r.reports, isEmpty);
    expect(calls, 0);
  });

  test('命中即停：第二个库命中后，后面的库不再查', () async {
    final List<String> called = <String>[];
    final BankChainResult r = await runBankChain(
      banks: _banks(10),
      parallel: 3,
      query: (AnswerBankProfile p) async {
        called.add(p.id);
        await _tick();
        return BankLinkOutcome(
          hits: p.id == 'b2' ? const <BankHit>[_hit] : const <BankHit>[],
        );
      },
    );
    expect(r.hasHit, isTrue);
    expect(r.source?.id, 'b2');
    expect(r.hit?.answer, 'A');
    expect(called.length, lessThanOrEqualTo(3), reason: '只应开首批三个');
    expect(
      r.reports.where((BankLinkReport x) => x.state == BankLinkState.skipped),
      isNotEmpty,
    );
  });

  test('状态报告按配置顺序回：界面能一一对上', () async {
    final BankChainResult r = await runBankChain(
      banks: _banks(6),
      parallel: 3,
      query: (AnswerBankProfile p) async => const BankLinkOutcome(),
    );
    expect(r.reports.map((BankLinkReport x) => x.id),
        <String>['b1', 'b2', 'b3', 'b4', 'b5', 'b6']);
    expect(r.hasHit, isFalse);
    expect(
      r.reports.every((BankLinkReport x) => x.state == BankLinkState.empty),
      isTrue,
    );
  });

  test('并行上限：同时最多 3 个请求在飞', () async {
    int running = 0;
    int peak = 0;
    await runBankChain(
      banks: _banks(9),
      parallel: 3,
      perBankTimeout: const Duration(seconds: 2),
      query: (AnswerBankProfile p) async {
        running++;
        if (running > peak) peak = running;
        await _tick();
        running--;
        return const BankLinkOutcome();
      },
    );
    expect(peak, 3);
  });

  test('单库超时：记超时状态，同批其他库照常收结果', () async {
    final BankChainResult r = await runBankChain(
      banks: _banks(3),
      parallel: 3,
      perBankTimeout: const Duration(milliseconds: 30),
      query: (AnswerBankProfile p) => p.id == 'b1'
          ? Completer<BankLinkOutcome>().future
          : Future<BankLinkOutcome>.value(const BankLinkOutcome()),
    );
    expect(r.hasHit, isFalse);
    expect(r.reports.first.state, BankLinkState.timeout);
    expect(r.reports[1].state, BankLinkState.empty);
  });

  test('库报错只报一次：两条错误只带第一条', () async {
    final BankChainResult r = await runBankChain(
      banks: _banks(2),
      parallel: 1,
      query: (AnswerBankProfile p) async {
        if (p.id == 'b1') throw Exception('boom');
        return const BankLinkOutcome(error: '触发流控限制');
      },
    );
    expect(r.error, contains('Exception'));
    expect(r.error, isNot(contains('流控')));
    expect(r.reports[0].state, BankLinkState.error);
    expect(r.reports[1].state, BankLinkState.error);
    expect(r.reports[1].message, '触发流控限制');
  });

  test('总预算用完就停手，剩下的库标跳过', () async {
    final BankChainResult r = await runBankChain(
      banks: _banks(6),
      parallel: 2,
      perBankTimeout: const Duration(seconds: 2),
      totalBudget: const Duration(milliseconds: 10),
      query: (AnswerBankProfile p) async {
        await _tick(15);
        return const BankLinkOutcome();
      },
    );
    expect(r.hasHit, isFalse);
    expect(
      r.reports.where((BankLinkReport x) => x.state == BankLinkState.skipped),
      hasLength(4),
    );
  });

  test('同批命中后不等慢库：结果不被拖住', () async {
    final Stopwatch sw = Stopwatch()..start();
    final BankChainResult r = await runBankChain(
      banks: _banks(3),
      parallel: 3,
      perBankTimeout: const Duration(seconds: 3),
      query: (AnswerBankProfile p) async {
        if (p.id == 'b1') {
          await _tick(5);
          return const BankLinkOutcome(hits: <BankHit>[_hit]);
        }
        await _tick(2000);
        return const BankLinkOutcome();
      },
    );
    expect(r.source?.id, 'b1');
    expect(sw.elapsedMilliseconds, lessThan(500));
  });

  test('先报错后命中：结果带命中，也带一次说明', () async {
    final BankChainResult r = await runBankChain(
      banks: _banks(2),
      parallel: 1,
      query: (AnswerBankProfile p) async {
        if (p.id == 'b1') return const BankLinkOutcome(error: '令牌为空');
        return const BankLinkOutcome(hits: <BankHit>[_hit]);
      },
    );
    expect(r.hasHit, isTrue);
    expect(r.error, '令牌为空');
    expect(r.source?.id, 'b2');
  });
}
