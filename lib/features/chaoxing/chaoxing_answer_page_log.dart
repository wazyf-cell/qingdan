/// 答题页的「本次会话看过哪些页」留档（诊断用，不参与作答逻辑）。
///
/// 起因：单题页每种题型（单选 / 多选 / 判断 / 填空 / 简答）的 DOM 完全不同，
/// 而一页只渲染一题，靠点界面抓不到全部形态。这里在每次页面加载完时把
/// HTML 记下来，导出诊断包时一起落盘，就能一次拿到整卷的页面本体。
///
/// 只在内存里留最近 [maxPages] 页、每页截断到 [maxChars]，避免长卷把内存吃满。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// 一次页面留档：加载的地址 + 当时的 HTML。
class AnswerPageSnapshot {
  const AnswerPageSnapshot({required this.url, required this.html});

  final String url;
  final String html;
}

/// 本轮会话的页面留档；答题页持有唯一实例，跑完导出后清空。
class AnswerPageLog {
  AnswerPageLog({this.maxPages = 80, this.maxChars = 200000});

  final int maxPages;
  final int maxChars;

  final List<AnswerPageSnapshot> _items = <AnswerPageSnapshot>[];

  List<AnswerPageSnapshot> get items => List<AnswerPageSnapshot>.unmodifiable(_items);

  /// 记一页；同一地址重复加载（答题页翻回来）只保留最后一次。
  void add(String url, String? html) {
    if (html == null || html.isEmpty) return;
    _items.removeWhere((AnswerPageSnapshot s) => s.url == url);
    _items.add(AnswerPageSnapshot(
      url: url,
      html: html.length > maxChars ? html.substring(0, maxChars) : html,
    ));
    while (_items.length > maxPages) {
      _items.removeAt(0);
    }
  }

  void clear() => _items.clear();

  /// 把留档写进 [dir]/pages，返回写了几个文件。
  Future<int> writeTo(Directory dir) async {
    if (_items.isEmpty) return 0;
    final Directory pages = Directory('${dir.path}/pages');
    await pages.create(recursive: true);
    final List<Map<String, String>> index = <Map<String, String>>[];
    for (int i = 0; i < _items.length; i++) {
      final String name = '${i.toString().padLeft(2, '0')}.html';
      await File('${pages.path}/$name').writeAsString(_items[i].html);
      index.add(<String, String>{'file': 'pages/$name', 'url': _items[i].url});
    }
    await File('${dir.path}/pages.json')
        .writeAsString(const JsonEncoder.withIndent('  ').convert(index));
    return _items.length;
  }
}

/// 抓当前页并留档；页面每次加载完调一次，失败不抛（留档不该影响答题）。
Future<void> captureAnswerPage(
    InAppWebViewController controller, String? url, AnswerPageLog log) async {
  String? html;
  try {
    html = (await controller.evaluateJavascript(
            source: 'document.documentElement.outerHTML'))
        ?.toString();
  } on Exception {
    html = null;
  }
  log.add(url ?? '', html);
}
