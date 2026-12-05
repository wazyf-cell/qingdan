/// 模型调用的并发闸门：最多 [limit] 路同时在飞，其余排队（M7.2）。
///
/// 为什么要限 3 而不是「有多少发多少」：本地中转与免费额度会 429，
/// 而 [AiAnswerClient] 自带 1/2/4 秒退避，并发一高退避会互相叠加，
/// 反而比串行更慢。3 路是「吞吐翻倍且不打爆额度」的折中。
///
/// 只对「问模型」生效：题库查询本来就快，填写必须串行（保存是全局单把手）。
library;

import 'dart:async';

/// 可复用的并发信号量。
///
/// 用法：`await pool.run(() => solver.solve(q))`。槽位在 `work` 完成
/// （成功、抛异常、或提前返回）后立即归还，异常不会漏槽。
class SolvePool {
  SolvePool({this.limit = kDefaultSolveConcurrency});

  /// 默认并发上限：3 路。
  static const int kDefaultSolveConcurrency = 3;

  /// 上限硬顶：再多也没用，只会把退避叠加放大。
  static const int kMaxSolveConcurrency = 4;

  final int limit;

  int _inFlight = 0;
  final List<Completer<void>> _waiters = <Completer<void>>[];

  /// 当前在飞数量（测试用）。
  int get inFlight => _inFlight;

  /// 实际生效的并发上限（`limit` 夹到 [1, kMaxSolveConcurrency] 之后）。
  int get capacity => _cap;

  int get _cap => limit < 1 ? 1 : (limit > kMaxSolveConcurrency ? kMaxSolveConcurrency : limit);

  Future<T> run<T>(Future<T> Function() work) async {
    await _acquire();
    try {
      return await work();
    } finally {
      _release();
    }
  }

  Future<void> _acquire() async {
    if (_inFlight < _cap) {
      _inFlight++;
      return;
    }
    final Completer<void> cue = Completer<void>();
    _waiters.add(cue);
    await cue.future;
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      // 直接把手上的槽位转给排队的那个，先减后加净值为零。
      final Completer<void> cue = _waiters.removeAt(0);
      if (!cue.isCompleted) cue.complete();
      return;
    }
    if (_inFlight > 0) _inFlight--;
  }
}
