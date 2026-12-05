/// 整卷预取的并行读取器（M7.4）：多开几个隐藏 WebView，同时把几页题目读上来。
///
/// 为什么只并行「读」：页面把「保存当前题」做进了「下一题」按钮的
/// `submitForm` 里——直接 `loadUrl` 跳页，服务端收不到答案。而读是纯 GET，
/// `loadUrl(index=n)` 已在 2026-12-01 夹具上验到 41/41 一致，所以并行只放
/// 在读这一段；写仍然留在可见 WebView 上一页一页点。
///
/// 池子是「车道」模型：一条车道一个 WebView，车道内串行、车道间并行。
/// 题号与页面对不上（[awaitIndexPage] 的 `current` 校验）就返回 null，
/// 由编排层退回串行 `loadIndex`。
library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'chaoxing_answer_prefetch.dart';
import 'chaoxing_answer_prefetch_bridge.dart';
import 'chaoxing_answer_single_bridge.dart';
import 'chaoxing_answer_single_scripts.dart';
import 'chaoxing_answer_stop.dart';
import 'chaoxing_answer_types.dart';
import 'chaoxing_answer_webview.dart';

/// 隐藏 WebView 的条数。连可见的那一个，整轮最多同时开 3 个 WebView：
/// 再多在手机上就是拿内存换一两秒，不划算。
///
/// 构建期可用 `--dart-define=lanes=0` 关掉并行（退回串行读），只作测量基线；
/// 正式包不传，恒为 2。
const int kDefaultPrefetchLanes = int.fromEnvironment('lanes', defaultValue: 2);

/// 一页的读取通道：真机上是隐藏 WebView，单测里是假实现。
abstract class IndexLane {
  Future<void> load(String url);
  Future<String?> extract();
}

/// 按题号读一页。实现可以是单 WebView 串行，也可以是隐藏 WebView 池。
abstract class IndexReader {
  /// 读第 [index] 题（0 基）；换不过去返回 null。
  Future<SinglePageData?> read(int index, {bool Function()? stop});

  /// 收工：不再接受新的读取，在途的读让它自己超时。
  Future<void> dispose();
}

/// 车道：一个通道 + 一次「换页 → 等题号对上」。
class _Lane {
  _Lane(this.lane);

  final IndexLane lane;

  Future<SinglePageData?> read(NavParams nav, int index,
      {bool Function()? stop}) async {
    try {
      await lane.load(nav.urlFor(index)).timeout(kSingleCallTimeout);
    } on Exception {
      return null;
    }
    return awaitIndexPage(extract: lane.extract, want: index + 1, stop: stop);
  }
}

/// 多通道并行读。
class WebViewIndexReader implements IndexReader {
  WebViewIndexReader({
    required this.nav,
    required List<IndexLane> lanes,
    this.onClose,
  }) : _free = Queue<_Lane>.of(lanes.map(_Lane.new));

  final NavParams nav;
  final Future<void> Function()? onClose;
  final Queue<_Lane> _free;
  final Queue<Completer<_Lane?>> _waiters = Queue<Completer<_Lane?>>();
  bool _closed = false;

  @override
  Future<SinglePageData?> read(int index, {bool Function()? stop}) async {
    if (_closed || index < 0) return null;
    if (stop?.call() ?? false) return null;
    final _Lane? lane = await _take();
    if (lane == null) return null;
    try {
      return await lane.read(nav, index, stop: stop);
    } on Exception {
      return null;
    } finally {
      _give(lane);
    }
  }

  Future<_Lane?> _take() async {
    if (_free.isNotEmpty) return _free.removeFirst();
    if (_closed) return null;
    final Completer<_Lane?> c = Completer<_Lane?>();
    _waiters.add(c);
    return c.future;
  }

  void _give(_Lane lane) {
    if (_closed) return;
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete(lane);
    } else {
      _free.addLast(lane);
    }
  }

  @override
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    while (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete(null);
    }
    _free.clear();
    await onClose?.call();
  }
}

/// 真机通道：一个隐藏 WebView。
class WebViewIndexLane implements IndexLane {
  WebViewIndexLane(this.web);

  final InAppWebViewController web;

  @override
  Future<void> load(String url) =>
      web.loadUrl(urlRequest: URLRequest(url: WebUri(url)));

  @override
  Future<String?> extract() async {
    try {
      final Object? r = await web
          .evaluateJavascript(source: kExtractSingleQuestionJs)
          .timeout(kSingleCallTimeout);
      return r?.toString();
    } on Exception {
      // 跳转中 / 页面已销毁都按无响应处理，让轮询继续。
      return null;
    }
  }
}

/// 起 [lanes] 个隐藏 WebView，包成并行读取器。
///
/// 返回 null = 一个都没起来（插件不可用 / 平台不支持），调用方退回串行。
/// 隐藏 WebView 与可见的那个共享 CookieManager，登录态天然一致。
Future<WebViewIndexReader?> openHiddenIndexReader(
  NavParams nav, {
  int lanes = kDefaultPrefetchLanes,
}) async {
  final List<HeadlessInAppWebView> views = <HeadlessInAppWebView>[];
  final List<IndexLane> channels = <IndexLane>[];
  try {
    for (int i = 0; i < lanes; i++) {
      final Completer<InAppWebViewController?> ready =
          Completer<InAppWebViewController?>();
      final HeadlessInAppWebView view = HeadlessInAppWebView(
        initialSettings: answerWebViewSettings(),
        initialUserScripts: answerUserScripts(),
        onWebViewCreated: (InAppWebViewController c) => ready.complete(c),
      );
      views.add(view);
      await view.run();
      final InAppWebViewController? c =
          await ready.future.timeout(const Duration(seconds: 8));
      if (c == null) continue;
      channels.add(WebViewIndexLane(c));
    }
  } on Exception {
    for (final HeadlessInAppWebView v in views) {
      await v.dispose();
    }
    return null;
  }
  if (channels.isEmpty) return null;
  return WebViewIndexReader(
    nav: nav,
    lanes: channels,
    onClose: () async {
      for (final HeadlessInAppWebView v in views) {
        await v.dispose();
      }
    },
  );
}

/// 把整卷按题号读一遍，返回 `下标 = 题号 - 1` 的页面列表。
///
/// 两种读法，成败都不影响语义：
///  1. [openReader] 起得来 → 多条车道并行读，读到的页先落进结果；
///  2. 并行起不来 / 某页并行读失败 → 那一页改走可见 WebView 的串行
///     [PrefetchBridge.loadIndex]（顺带把可见页也停在那一题，回填正好从这儿接上）。
///
/// 任何一页两条路都读不到就停在这里（返回已读到的部分），由调用方判断够不够。
/// 并行与串行读到的页**都**按题号入位，所以回填顺序与以前完全一致。
Future<List<SinglePageData>?> readPaper({
  required PrefetchBridge bridge,
  required NavParams nav,
  required RunStopSignal stop,
  Future<IndexReader?> Function(NavParams nav)? openReader,
}) async {
  final int total = nav.total;
  final List<SinglePageData?> slots = List<SinglePageData?>.filled(total, null);
  final Stopwatch watch = Stopwatch()..start();

  IndexReader? reader;
  if (openReader != null) {
    try {
      reader = await openReader(nav);
    } on Exception catch (e) {
      debugPrint('[prefetch] 并行读取器起不来，改串行：$e');
      reader = null;
    }
  }

  try {
    if (reader != null) {
      debugPrint('[prefetch] 并行读 $total 页');
      final List<Future<void>> tasks = <Future<void>>[];
      for (int i = 0; i < total; i++) {
        tasks.add(() async {
          if (stop.stopped) return;
          final SinglePageData? p =
              await reader!.read(i, stop: () => stop.stopped);
          if (p == null) return;
          // 页面自报的题号优先（车道可能因超时读到了相邻页），但只在
          // 1..total 之间才认；越界说明服务端回了别的卷，按本题号落位。
          final int at = p.current >= 1 && p.current <= total ? p.current - 1 : i;
          slots[at] = p;
        }());
      }
      await Future.wait(tasks);
    }
  } on Exception catch (e) {
    debugPrint('[prefetch] 并行读中断：$e');
  } finally {
    await reader?.dispose();
  }

  // 缺页补读：串行走可见 WebView，保持「可见页最后停在哪一题」可控。
  final int parallelRead = slots.whereType<SinglePageData>().length;
  final int parallelMs = watch.elapsedMilliseconds;
  if (!stop.stopped) {
    for (int i = 0; i < total; i++) {
      if (slots[i] != null) continue;
      if (stop.stopped) break;
      final SinglePageData? p = await bridge.loadIndex(i);
      if (p == null) {
        debugPrint('[prefetch] 第 ${i + 1} 页没换过去，预取到此为止');
        break;
      }
      slots[i] = p;
    }
  }

  final List<SinglePageData> paper =
      slots.whereType<SinglePageData>().toList(growable: false);
  // 取题耗时只在这里打一次，并行与串行两条路的数字可直接对比。
  debugPrint('[prefetch] 取题 ${paper.length}/$total 页，'
      '共 ${watch.elapsedMilliseconds}ms'
      '（并行 $parallelRead 页 ${parallelMs}ms，'
      '补读 ${paper.length - parallelRead} 页 '
      '${watch.elapsedMilliseconds - parallelMs}ms）');
  if (paper.length < total) {
    debugPrint('[prefetch] 只读到 ${paper.length}/$total 页');
  }
  return paper;
}
