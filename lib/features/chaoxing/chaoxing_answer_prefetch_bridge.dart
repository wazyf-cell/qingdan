/// 整卷预取桥：在单题桥上多一个「直接跳到第 n 题」。
///
/// 与 [ChaoxingSingleBridge] 的关系是**包一层**而不是继承：单题桥的十来个
/// JS 往返是「当前页」的语义，预取桥只多一件事——换页。分开的好处是
/// 老链路（点「下一题」+ 轮询）原样保留，预取不通时一行代码就能退回去。
library;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'chaoxing_answer_prefetch.dart';
import 'chaoxing_answer_single_bridge.dart';
import 'chaoxing_answer_types.dart';

/// 单题页 + 直达任意题号。
abstract class PrefetchBridge implements SingleQuestionBridge {
  /// 读当前页的导航参数；不在单题页或读不到时返回 null。
  Future<NavParams?> readNav();

  /// 直接加载第 [index] 题（0 基）并等到页面真的换成它。
  /// 返回 null = 没换成（服务端不认 / 超时），调用方据此退回逐页翻。
  Future<SinglePageData?> loadIndex(int index);
}

class ChaoxingPrefetchBridge implements PrefetchBridge, AnswerPageBridge {
  ChaoxingPrefetchBridge(this._web) : _inner = ChaoxingSingleBridge(_web);

  final InAppWebViewController _web;
  final ChaoxingSingleBridge _inner;

  /// 导航参数一个作业内不变，读到一次就缓存，避免每页多一次 JS 往返。
  NavParams? _nav;
  bool _navTried = false;

  @override
  Future<NavParams?> readNav() async {
    if (_navTried) return _nav;
    _navTried = true;
    try {
      final Object? raw = await _web
          .evaluateJavascript(source: kReadNavParamsJs)
          .timeout(kSingleCallTimeout);
      _nav = parseNavParams(raw?.toString());
    } on Exception {
      _nav = null;
    }
    return _nav;
  }

  @override
  Future<SinglePageData?> loadIndex(int index) async {
    if (index < 0) return null;
    final NavParams? nav = await readNav();
    if (nav == null) return null;
    try {
      await _web
          .loadUrl(urlRequest: URLRequest(url: WebUri(nav.urlFor(index))))
          .timeout(kSingleCallTimeout);
    } on Exception {
      return null;
    }
    return awaitIndexPage(
      extract: _inner.extractSingle,
      want: index + 1,
    );
  }

  // ---- 以下全部委托给单题桥 ----------------------------------------------

  @override
  Future<String?> currentUrl() => _inner.currentUrl();

  @override
  Future<String?> extractSingle() => _inner.extractSingle();

  @override
  Future<String?> fillSingle(Map<String, Object?> payload) =>
      _inner.fillSingle(payload);

  @override
  Future<String?> nextSingle() => _inner.nextSingle();

  @override
  Future<String?> prevSingle() => _inner.prevSingle();

  @override
  Future<String?> jumpByAnswerCard({
    required int current,
    required int total,
    required List<int> answered,
  }) =>
      _inner.jumpByAnswerCard(
          current: current, total: total, answered: answered);

  @override
  Future<String?> extract() => _inner.extract();

  @override
  Future<String?> fillOne(Map<String, Object?> payload) =>
      _inner.fillOne(payload);

  @override
  Future<String?> clearOne(String qid) => _inner.clearOne(qid);

  @override
  Future<void> reveal(String qid, {String scope = ''}) =>
      _inner.reveal(qid, scope: scope);
}
