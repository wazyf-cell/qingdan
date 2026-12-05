/// 答题页上的两个确认框：清空重答，以及「这卷还没重做」的拦一道。
///
/// 单独成文件只为让答题页守住 300 行上限；逻辑上都跟「重跑一轮」有关：
/// 前者先按页面自己的逻辑取消已填，后者替用户在页面里点「重做」再解锁。
/// 两者都**不提交**。
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'chaoxing_answer_route.dart';

/// 弹确认框；返回 true 表示用户确认清空并重答。
Future<bool> confirmClearAndRestart(BuildContext context) async {
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext ctx) => AlertDialog(
      title: const Text('清空重答？'),
      content: const Text('会把页面上已填的答案按页面自己的逻辑取消，再重跑一遍，不会提交。'),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消')),
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空并重答')),
      ],
    ),
  );
  return ok == true;
}

/// 待重做卷的三条路：自己去点 / 让应用代点 / 不管了照样跑。
///
/// 2026-12-01 真机：这种卷子点选项只高亮、隐藏域不写值，跑完 49 题页面一个勾没有。
/// 「重做」按钮长在那张手机壳页里（和答题页同一个 WebView），肉眼不好找，
/// 所以除了「我自己去点」，再给一个「帮我点重做」——由应用在页面里点，
/// 点完重新探测一次，解锁了就直接往下跑。
enum RedoChoice { cancel, auto, force }

/// 问一句怎么办；默认按「自己去点」处理（返回 null 时不上手）。
Future<RedoChoice> askRedoPaper(BuildContext context) async {
  final RedoChoice? c = await showDialog<RedoChoice>(
    context: context,
    builder: (BuildContext ctx) => AlertDialog(
      title: const Text('这卷还没「重做」'),
      content: const Text('页面显示「未达到及格线，请重做」，'
          '现在点选项只会高亮、不会选中。\n'
          '可以让应用替你在页面里点「重做」。'),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(RedoChoice.cancel),
            child: const Text('我自己去点')),
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(RedoChoice.auto),
            child: const Text('帮我点重做')),
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(RedoChoice.force),
            child: const Text('仍然作答')),
      ],
    ),
  );
  return c ?? RedoChoice.cancel;
}

/// 在页面里找「重做」并点下去。只在页头确实写着「待重做」时才动手，
/// 免得在别的页面上瞎点；返回 `{ok, why}` 的 JSON 字符串。
const String kClickRedoButtonJs = r'''
(function () {
  var body = document.body ? (document.body.innerText || '') : '';
  if (!/未达到及格线|请重做/.test(body)) { return '{"ok":false,"why":"no-redo"}'; }
  var all = document.querySelectorAll('a,button,div,span,input');
  for (var i = 0; i < all.length; i++) {
    var el = all[i];
    var s = ((el.innerText || el.value || '') + '').replace(/\s/g, '');
    if (s === '重做') { el.click(); return '{"ok":true}'; }
  }
  return '{"ok":false,"why":"no-button"}';
})()
''';

/// 解析点按结果；认不出来一律当没点成。
bool redoClicked(Object? raw) {
  if (raw is! String) return false;
  try {
    final Object? v = jsonDecode(raw);
    return v is Map && v['ok'] == true;
  } catch (_) {
    return false;
  }
}

/// 开跑前的闸门：返回 null 表示可以开跑，返回文字表示停下并把它显示给用户。
Future<String?> redoGate(
    BuildContext context, InAppWebViewController web, AnswerRouteGate gate) async {
  final RedoChoice choice = await askRedoPaper(context);
  if (choice == RedoChoice.cancel) return '先去页面里点「重做」，回来再点「开始答题」';
  if (choice == RedoChoice.force) return null;
  final Object? raw = await web.evaluateJavascript(source: kClickRedoButtonJs);
  if (!redoClicked(raw)) return '页面里没找到「重做」按钮，请手动点一下';
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  if (await gate.recheckRedo(web)) return '点了「重做」但页面还没解锁，稍等一下再试';
  return null;
}
