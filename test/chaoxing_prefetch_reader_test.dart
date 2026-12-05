import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/features/chaoxing/chaoxing_answer_parse.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_prefetch.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_prefetch_reader.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

import 'chaoxing_prefetch_harness.dart';

/// 假读取器：哪个题号给什么由 [handler] 决定，[delays] 用来打乱完成顺序。
class FakeIndexReader implements IndexReader {
  FakeIndexReader(this.handler, {this.delays = const <int, Duration>{}});

  final Future<SinglePageData?> Function(int index) handler;
  final Map<int, Duration> delays;

  final List<int> reads = <int>[];
  bool closed = false;

  @override
  Future<SinglePageData?> read(int index, {bool Function()? stop}) async {
    reads.add(index);
    final Duration d = delays[index] ?? Duration.zero;
    if (d > Duration.zero) await Future<void>.delayed(d);
    if (stop?.call() ?? false) return null;
    return handler(index);
  }

  @override
  Future<void> dispose() async => closed = true;
}

SinglePageData pageOf(int current, int total) =>
    parseSinglePage(pageJson(current, total))!;

String navJsonOf(int total) =>
    kNavJson.replaceFirst('"total":3', '"total":$total');

NavParams navOf(int total) => parseNavParams(navJsonOf(total))!;

FakePrefetchBridge bridgeOf(int total) => FakePrefetchBridge(
      pages: <String>[for (int i = 1; i <= total; i++) pageJson(i, total)],
      navJson: navJsonOf(total),
    );

void main() {
  group('readPaper 并行读取', () {
    test('读满全卷：完成顺序打乱也按题号入位，读完即收工', () async {
      final FakePrefetchBridge bridge = bridgeOf(3);
      // 第 1 页最慢、第 3 页最快：结果必须仍按 1,2,3 排。
      final FakeIndexReader reader = FakeIndexReader(
        (int i) async => pageOf(i + 1, 3),
        delays: <int, Duration>{
          0: const Duration(milliseconds: 30),
          1: const Duration(milliseconds: 15),
        },
      );
      final List<SinglePageData>? paper = await readPaper(
        bridge: bridge,
        nav: navOf(3),
        stop: RunStopSignal(),
        openReader: (NavParams nav) async => reader,
      );
      expect(paper, isNotNull);
      expect(paper!.map((SinglePageData p) => p.current).toList(), <int>[1, 2, 3]);
      // 并行读满了就不该再去动可见 WebView。
      expect(bridge.loads, isEmpty);
      expect(reader.reads.toSet(), <int>{0, 1, 2});
      expect(reader.closed, isTrue, reason: '读完必须 dispose 掉隐藏 WebView');
    });

    test('并行读失败的页退回可见 WebView，其余页不重复读', () async {
      final FakePrefetchBridge bridge = bridgeOf(3);
      final FakeIndexReader reader = FakeIndexReader(
        (int i) async => i == 1 ? null : pageOf(i + 1, 3),
      );
      final List<SinglePageData>? paper = await readPaper(
        bridge: bridge,
        nav: navOf(3),
        stop: RunStopSignal(),
        openReader: (NavParams nav) async => reader,
      );
      expect(paper!.map((SinglePageData p) => p.current).toList(), <int>[1, 2, 3]);
      expect(bridge.loads, <int>[1], reason: '只有缺的那页走串行');
      expect(reader.closed, isTrue);
    });

    test('并行读取器抛异常 → 整卷改串行，行为与并行化之前一致', () async {
      final FakePrefetchBridge bridge = bridgeOf(3);
      final List<SinglePageData>? paper = await readPaper(
        bridge: bridge,
        nav: navOf(3),
        stop: RunStopSignal(),
        openReader: (NavParams nav) async => throw Exception('插件不可用'),
      );
      expect(paper!.map((SinglePageData p) => p.current).toList(), <int>[1, 2, 3]);
      expect(bridge.loads, <int>[0, 1, 2]);
    });

    test('读取器起不来（返回 null）→ 同样整卷串行', () async {
      final FakePrefetchBridge bridge = bridgeOf(3);
      final List<SinglePageData>? paper = await readPaper(
        bridge: bridge,
        nav: navOf(3),
        stop: RunStopSignal(),
        openReader: (NavParams nav) async => null,
      );
      expect(paper!.length, 3);
      expect(bridge.loads, <int>[0, 1, 2]);
    });

    test('不给工厂（单测 / 旧调用点）→ 一条车道都不开，全串行', () async {
      final FakePrefetchBridge bridge = bridgeOf(3);
      final List<SinglePageData>? paper = await readPaper(
        bridge: bridge,
        nav: navOf(3),
        stop: RunStopSignal(),
      );
      expect(paper!.length, 3);
      expect(bridge.loads, <int>[0, 1, 2]);
    });

    test('已按下停止：不读、不补读，也不碰可见页', () async {
      final FakePrefetchBridge bridge = bridgeOf(3);
      final FakeIndexReader reader = FakeIndexReader(
        (int i) async => pageOf(i + 1, 3),
      );
      final RunStopSignal stop = RunStopSignal()..stop();
      final List<SinglePageData>? paper = await readPaper(
        bridge: bridge,
        nav: navOf(3),
        stop: stop,
        openReader: (NavParams nav) async => reader,
      );
      expect(paper, isEmpty);
      expect(bridge.loads, isEmpty);
      expect(reader.closed, isTrue);
    });

    test('页面自报题号越界（回错卷）不崩，按本题号落位', () async {
      final FakePrefetchBridge bridge = bridgeOf(3);
      final FakeIndexReader reader = FakeIndexReader(
        (int i) async => i == 2 ? pageOf(99, 3) : pageOf(i + 1, 3),
      );
      final List<SinglePageData>? paper = await readPaper(
        bridge: bridge,
        nav: navOf(3),
        stop: RunStopSignal(),
        openReader: (NavParams nav) async => reader,
      );
      expect(paper!.length, 3);
      expect(paper.map((SinglePageData p) => p.current).toList(), <int>[1, 2, 99]);
      expect(bridge.loads, isEmpty, reason: '槽位都填上了，不该再串行补读');
    });

    test('串行补读也失败时返回已读到的部分，不硬凑', () async {
      final FakePrefetchBridge bridge = FakePrefetchBridge(
        pages: <String>[pageJson(1, 3), pageJson(2, 3), pageJson(3, 3)],
        failIndex: (int i) => i == 2,
      );
      final FakeIndexReader reader = FakeIndexReader((int i) async => null);
      final List<SinglePageData>? paper = await readPaper(
        bridge: bridge,
        nav: navOf(3),
        stop: RunStopSignal(),
        openReader: (NavParams nav) async => reader,
      );
      // 串行在第 3 页断了：前两页留着，后面不再试。
      expect(paper!.map((SinglePageData p) => p.current).toList(), <int>[1, 2]);
      expect(bridge.loads, <int>[0, 1, 2]);
    });
  });
}
