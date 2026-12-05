/// 题库查询链：多库时「前 N 并行 + 短超时 + 命中即停 + 总预算」。
///
/// 为什么不是纯串行：单库超时 6 秒，10 个库全超时就是 60 秒一题，整卷跑不完。
/// 为什么不是全并行：一次挂 10 个请求，免费题库几乎必然限流。
/// 折中是「三个一批、命中即停」——正常情况第一个库就命中，最坏 4 批 × 6 秒 = 24 秒。
library;

import 'dart:async';

import 'answer_bank.dart';

/// 一个库被查一次的结果（由调用方把 `BankSearchResult` 转成这个形状）。
class BankLinkOutcome {
  const BankLinkOutcome(
      {this.hits = const <BankHit>[], this.error, this.notice});

  final List<BankHit> hits;
  final String? error;
  final String? notice;

  bool get isEmpty => hits.isEmpty;
}

/// 一个库这一次的状态，给界面画状态点用（纯内存，不落库）。
enum BankLinkState { hit, empty, timeout, error, skipped }

class BankLinkReport {
  const BankLinkReport({
    required this.id,
    required this.name,
    required this.state,
    this.message,
  });

  final String id;
  final String name;
  final BankLinkState state;
  final String? message;
}

/// 整条链的结果：命中时带 [hit] 与命中的那个库；没命中时 [reports] 说明过程。
class BankChainResult {
  const BankChainResult({
    this.hit,
    this.source,
    this.reports = const <BankLinkReport>[],
    this.error,
  });

  final BankHit? hit;
  final AnswerBankProfile? source;
  final List<BankLinkReport> reports;

  /// 链上第一条可读的错误（只报一次），给 toast 用。
  final String? error;

  bool get hasHit => hit != null;
}

/// 查一个库一次。
typedef BankQueryOnce = Future<BankLinkOutcome> Function(
    AnswerBankProfile profile);

/// 跑一条链。按 [banks] 顺序分组，每组最多 [parallel] 个并发；
/// 任一库命中立即返回；单库超过 [perBankTimeout] 记超时；总耗时超过
/// [totalBudget] 就停手，返回已经查到的结果。
Future<BankChainResult> runBankChain({
  required List<AnswerBankProfile> banks,
  required BankQueryOnce query,
  int parallel = 3,
  Duration perBankTimeout = const Duration(seconds: 8),
  Duration totalBudget = const Duration(seconds: 25),
}) async {
  if (banks.isEmpty) return const BankChainResult();
  final Stopwatch watch = Stopwatch()..start();
  final Map<String, BankLinkReport> byId = <String, BankLinkReport>{};
  String? firstError;
  BankHit? winnerHit;
  AnswerBankProfile? winnerSource;
  final Completer<void> signal = Completer<void>();
  final int group = parallel < 1 ? 1 : parallel;

  Future<void> probe(AnswerBankProfile p) async {
    if (signal.isCompleted) {
      byId[p.id] = BankLinkReport(
          id: p.id, name: p.name, state: BankLinkState.skipped);
      return;
    }
    BankLinkOutcome outcome;
    try {
      outcome = await query(p).timeout(perBankTimeout);
    } on TimeoutException {
      byId[p.id] = BankLinkReport(
          id: p.id, name: p.name, state: BankLinkState.timeout);
      return;
    } on Exception catch (e) {
      byId[p.id] = BankLinkReport(
          id: p.id,
          name: p.name,
          state: BankLinkState.error,
          message: '${e.runtimeType}');
      firstError ??= '题库不可用（${e.runtimeType}），其余题交给 AI';
      return;
    }
    if (outcome.hits.isNotEmpty) {
      byId[p.id] = BankLinkReport(
          id: p.id, name: p.name, state: BankLinkState.hit);
      if (!signal.isCompleted) {
        winnerHit = outcome.hits.first;
        winnerSource = p;
        signal.complete();
      }
      return;
    }
    byId[p.id] = BankLinkReport(
      id: p.id,
      name: p.name,
      state: outcome.error != null ? BankLinkState.error : BankLinkState.empty,
      message: outcome.error ?? outcome.notice,
    );
    if (outcome.error != null) firstError ??= outcome.error;
  }

  for (int i = 0; i < banks.length; i += group) {
    final List<AnswerBankProfile> batch =
        banks.sublist(i, (i + group) > banks.length ? banks.length : i + group);
    final List<Future<void>> futures =
        batch.map((AnswerBankProfile p) => probe(p)).toList(growable: false);
    // 等「首个命中」或「本批全部跑完」；命中不等同批的其他库。
    await Future.any<void>(<Future<void>>[
      signal.future,
      Future.wait(futures),
    ]);
    if (winnerHit != null) break;
    if (watch.elapsed >= totalBudget) {
      for (final AnswerBankProfile p in banks.skip(i + group)) {
        byId[p.id] = BankLinkReport(
            id: p.id, name: p.name, state: BankLinkState.skipped);
      }
      break;
    }
  }

  final List<BankLinkReport> reports = <BankLinkReport>[
    for (final AnswerBankProfile p in banks)
      byId[p.id] ??
          BankLinkReport(
              id: p.id, name: p.name, state: BankLinkState.skipped),
  ];
  if (winnerHit == null) {
    return BankChainResult(reports: reports, error: firstError);
  }
  return BankChainResult(
    hit: winnerHit,
    source: winnerSource,
    reports: reports,
    error: firstError,
  );
}