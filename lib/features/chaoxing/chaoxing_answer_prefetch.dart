/// 整卷预取的导航底座：从页面 hidden 域读出「不带 index 的基址」，
/// 再按 0 基题号拼出任意一页的地址。
///
/// 为什么能这么干（2026-12-01 决定性实验，49 页夹具）：
///  1. 同一份作业只要带齐 `workAnswerId + enc`，把 `index` 换成任意 0 基序号，
///     服务端就返回那一题；41/41 次与点位一致，`input#index` 也随之为 0 基。
///  2. 电脑版 `/work/doHomeWorkNew` 即使参数齐全仍回 3004 错误页（757 字节），
///     所以预取只走手机版单题页 `/work/phone/doHomeWork`。
///
/// 注意：`loadUrl` 在真机上是**异步生效**的——刚调完时老页面的 JS 上下文还会
/// 应答一会儿，所以不能「loadUrl 完立刻 extract」，必须轮询到题号对上为止。
library;

import 'chaoxing_answer_parse.dart';
import 'chaoxing_answer_types.dart';

/// 读导航参数的 JS：只读 DOM，不改页面。
///
/// 页面把一组 hidden 域渲染在表单里（2026-12-01 从 49 页夹具核对过）：
/// `courseId / classId / workRelationId / workRelationAnswerId / knowledgeid /
/// enc / source`。`mooc=1` 是页面地址里的常量，hidden 域里没有。
const String kReadNavParamsJs = r'''
(function () {
  var val = function (id) {
    var el = document.getElementById(id);
    if (!el) { el = document.querySelector('[name="' + id + '"]'); }
    return el ? String(el.value || '') : '';
  };
  var idx = -1;
  var ie = document.getElementById('index');
  if (ie) { idx = parseInt(String(ie.value || ''), 10); }
  var total = 0;
  var card = document.querySelector('ul.AnswerCard');
  var t = String(card ? (card.innerText || card.textContent) : '');
  var m = /(\d{1,3})\s*[\/／]\s*(\d{1,3})/.exec(t);
  if (m) { total = parseInt(m[2], 10); }
  return JSON.stringify({
    index: isNaN(idx) ? -1 : idx,
    total: total,
    courseId: val('courseId'),
    classId: val('classId'),
    workId: val('workRelationId'),
    workAnswerId: val('workRelationAnswerId'),
    knowledgeid: val('knowledgeid'),
    enc: val('enc'),
    source: val('source'),
    origin: String(location.origin || ''),
    path: String(location.pathname || '')
  });
})()
''';

/// 预取一个页面的等待参数：一次 `loadUrl` 之后轮询多久、多密。
///
/// 真机上整页跳转 1–3 秒；给 40 次 × 250ms ≈ 10 秒，是「弱网也别误判」的余量，
/// 不是常态耗时。首次轮询前先静置 [kPrefetchSettle]，避开老页面的应答。
const Duration kPrefetchSettle = Duration(milliseconds: 600);
const Duration kPrefetchPollGap = Duration(milliseconds: 250);
const int kPrefetchPollTries = 40;

/// 预取地址里用到的导航参数（纯数据）。
class NavParams {
  const NavParams({
    required this.index,
    required this.total,
    required this.courseId,
    required this.classId,
    required this.workId,
    required this.workAnswerId,
    required this.knowledgeid,
    required this.enc,
    required this.source,
    required this.origin,
    required this.path,
  });

  /// 当前页的 0 基题号；读不到为 -1。
  final int index;

  /// 总题数；读不到为 0。
  final int total;

  final String courseId;
  final String classId;
  final String workId;
  final String workAnswerId;
  final String knowledgeid;
  final String enc;
  final String source;
  final String origin;
  final String path;

  /// 拼地址所需的关键参数齐不齐。缺一个就预取不了，交回逐页翻。
  bool get complete =>
      courseId.isNotEmpty &&
      classId.isNotEmpty &&
      workId.isNotEmpty &&
      workAnswerId.isNotEmpty &&
      enc.isNotEmpty &&
      origin.isNotEmpty &&
      path.isNotEmpty &&
      path.contains('/work/phone/doHomeWork');

  /// 不带 index 的基址（参数顺序与页面自己拼的一致）。
  String get baseUrl => '$origin$path?courseId=$courseId&classId=$classId'
      '&workId=$workId&workAnswerId=$workAnswerId'
      '&knowledgeid=${knowledgeid.isEmpty ? '0' : knowledgeid}'
      '&enc=$enc&mooc=1&source=${source.isEmpty ? '0' : source}';

  /// 第 [zeroBased] 题的整页地址（0 基，与 `input#index` 同一套编号）。
  String urlFor(int zeroBased) =>
      '$baseUrl&index=$zeroBased&keyboardDisplayRequiresUserAction=1#INNER';
}

/// 解析导航参数；不是 JSON 或缺关键字段时返回 null。
NavParams? parseNavParams(String? raw) {
  final Map<String, Object?>? m = mapOfJson(raw);
  if (m == null) return null;
  String s(String key) => (m[key] ?? '').toString();
  final NavParams p = NavParams(
    index: (m['index'] as num?)?.toInt() ?? -1,
    total: (m['total'] as num?)?.toInt() ?? 0,
    courseId: s('courseId'),
    classId: s('classId'),
    workId: s('workId'),
    workAnswerId: s('workAnswerId'),
    knowledgeid: s('knowledgeid'),
    enc: s('enc'),
    source: s('source'),
    origin: s('origin'),
    path: s('path'),
  );
  return p.complete ? p : null;
}

/// 等页面真的换成第 [want] 题（1 基）。
///
/// 抽成自由函数（只吃一个 extract 闭包）是为了能脱离 WebView 单测：
/// 真机上的「老页面还在应答」这类时序问题，只能靠假闭包覆盖。
Future<SinglePageData?> awaitIndexPage({
  required Future<String?> Function() extract,
  required int want,
  Duration settle = kPrefetchSettle,
  Duration gap = kPrefetchPollGap,
  int tries = kPrefetchPollTries,
  bool Function()? stop,
}) async {
  await Future<void>.delayed(settle);
  for (int i = 0; i < tries; i++) {
    if (stop?.call() ?? false) return null;
    final SinglePageData? p = parseSinglePage(await extract());
    if (p != null && p.current == want) return p;
    await Future<void>.delayed(gap);
  }
  return null;
}
