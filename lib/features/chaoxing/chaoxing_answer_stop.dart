/// 一轮答题的停止信号：让「AI 卡住」不再把用户钉在「正在作答 n/m」上。
///
/// 为什么要它：一次模型调用最坏 4 次尝试 × 60 秒，整卷下来十几分钟没有任何
/// 出口；用户需要的是「现在停下，已填的保留」，而不是等超时。
///
/// 停止只做**协作式收尾**：在途的 HTTP 请求不强行 abort（dart:io 的共享
/// HttpClient 关掉会连累题库请求），只是不再等它——结果到了直接丢弃。
library;

import 'dart:async';

class RunStopSignal {
  bool _stopped = false;
  final List<Completer<void>> _waiters = <Completer<void>>[];

  bool get stopped => _stopped;

  /// 置位后：之后每次 [race] 立刻返回 null，正在等的那些也当场返回。
  void stop() {
    if (_stopped) return;
    _stopped = true;
    for (final Completer<void> w in _waiters) {
      if (!w.isCompleted) w.complete();
    }
    _waiters.clear();
  }

  /// 等 [work] 或停止信号，谁先到算谁：
  /// 工作完成 → 原样返回值 / 抛出它自己的异常；先停止 → 返回 null。
  ///
  /// 停止之后 [work] 的异常会被吞掉，避免变成无人接的 uncaught error。
  Future<T?> race<T>(Future<T> work) {
    if (_stopped) return Future<T?>.value();
    final Completer<void> cue = Completer<void>();
    _waiters.add(cue);
    final Future<T?> guarded = work.then<T?>(
      (T v) => v,
      onError: (Object e, StackTrace s) {
        if (cue.isCompleted) return null; // 已停止：这一题的结果作废
        Error.throwWithStackTrace(e, s);
      },
    );
    return Future.any<T?>(<Future<T?>>[
      guarded,
      cue.future.then<T?>((_) => null),
    ]).whenComplete(() => _waiters.remove(cue));
  }
}

/// 暂停闸门：只停在「一题答完」的边界上，绝不填一半停住。
///
/// 为什么不直接暂停 HTTP：正在填的那一题已经点了选项 / 写进了 UEditor，
/// 半途停手会留下一个只填了一半的题，比不停更糟。所以循环在每题收尾之后
/// `await gate.wait()`，暂停只让「下一题」不开始。
///
/// 与 [RunStopSignal] 的区别：停止是终局（不再恢复），暂停是可逆的等待。
/// 两者可以同时生效——循环里统一写成 `await stop.race(gate.wait())`，
/// 暂停中按「停止」也能立刻退出，不会卡死在闸门上。
class PauseGate {
  bool _paused = false;
  final List<Completer<void>> _waiters = <Completer<void>>[];

  bool get paused => _paused;

  void pause() => _paused = true;

  /// 放行所有在等的循环；没暂停时调用无副作用。
  void resume() {
    if (!_paused) return;
    _paused = false;
    for (final Completer<void> w in _waiters) {
      if (!w.isCompleted) w.complete();
    }
    _waiters.clear();
  }

  /// 暂停中就在这里等，直到 [resume]；没暂停立刻返回。
  Future<void> wait() {
    if (!_paused) return Future<void>.value();
    final Completer<void> cue = Completer<void>();
    _waiters.add(cue);
    return cue.future.whenComplete(() => _waiters.remove(cue));
  }
}
