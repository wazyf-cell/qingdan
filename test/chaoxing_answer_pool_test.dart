// 并发闸门的单测：上限、排队顺序、异常不漏槽、实测吞吐。
//
// 「最多 3 路」这件事必须可量化：这里用注入的固定延时跑同一批任务，
// 把串行与池化的耗时都打出来，断言池化确实更快——不靠估。

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/features/chaoxing/chaoxing_answer_pool.dart';

void main() {
  group('SolvePool', () {
    test('上限 3：9 个任务同时在飞的数量不超过 3', () async {
      final SolvePool pool = SolvePool(limit: 3);
      int peak = 0;
      final List<Future<int>> all = <Future<int>>[
        for (int i = 0; i < 9; i++)
          pool.run<int>(() async {
            final int now = pool.inFlight;
            if (now > peak) peak = now;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return i;
          }),
      ];
      final List<int> got = await Future.wait(all);
      expect(got, List<int>.generate(9, (int i) => i));
      expect(peak, 3, reason: '同时在飞必须正好顶到 3，不能更多');
      expect(pool.inFlight, 0, reason: '全部结束后槽位必须归还干净');
    });

    test('异常不漏槽：抛异常的任务照样归还槽位', () async {
      final SolvePool pool = SolvePool(limit: 1);
      await expectLater(
        pool.run<int>(() async => throw StateError('boom')),
        throwsStateError,
      );
      expect(pool.inFlight, 0);
      // 槽位回来了，下一个任务不该卡住。
      final int v = await pool
          .run<int>(() async => 7)
          .timeout(const Duration(seconds: 1));
      expect(v, 7);
    });

    test('limit 越界被夹到 [1, 4]', () async {
      final SolvePool low = SolvePool(limit: 0);
      expect(await low.run<int>(() async => 1), 1);
      final SolvePool high = SolvePool(limit: 99);
      int peak = 0;
      await Future.wait(<Future<int>>[
        for (int i = 0; i < 8; i++)
          high.run<int>(() async {
            final int now = high.inFlight;
            if (now > peak) peak = now;
            await Future<void>.delayed(const Duration(milliseconds: 10));
            return i;
          }),
      ]);
      expect(peak, SolvePool.kMaxSolveConcurrency,
          reason: '硬顶 4，再多只会把退避叠加放大');
    });

    test('实测：9 题 × 120ms，池化比串行快约 3 倍', () async {
      const int n = 9;
      const Duration latency = Duration(milliseconds: 120);

      final Stopwatch serialWatch = Stopwatch()..start();
      for (int i = 0; i < n; i++) {
        await Future<void>.delayed(latency);
      }
      serialWatch.stop();

      final SolvePool pool = SolvePool(limit: 3);
      final Stopwatch pooledWatch = Stopwatch()..start();
      await Future.wait(<Future<void>>[
        for (int i = 0; i < n; i++)
          pool.run<void>(() => Future<void>.delayed(latency)),
      ]);
      pooledWatch.stop();

      // ignore: avoid_print
      print('[pool] $n 题 × ${latency.inMilliseconds}ms：'
          '串行 ${serialWatch.elapsedMilliseconds}ms → '
          '3 路 ${pooledWatch.elapsedMilliseconds}ms');
      expect(pooledWatch.elapsed, lessThan(serialWatch.elapsed),
          reason: '池化必须真的更快');
      // 理论上限是 ceil(9/3)=3 个批次；给一点调度余量。
      expect(pooledWatch.elapsedMilliseconds,
          lessThan(serialWatch.elapsedMilliseconds ~/ 2),
          reason: '9 题分 3 批，至少要比串行快一倍');
    });
  });
}
