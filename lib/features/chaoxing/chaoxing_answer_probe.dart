/// 整卷探测：只读 DOM，数顶层文档与同源 iframe 里渲染出的题目数。
///
/// 从 `chaoxing_answer_route.dart` 拆出来守住 300 行；路由只关心「探测结果 →
/// 下一步做什么」，DOM 细节全在这里。
library;

/// 探测脚本：页面是否真的渲染出多道题（整卷）。
///
/// 只读 DOM，不改页面；失败也返回 JSON，避免调用方拿到 null 无法区分。
/// iframe 逐个读 `contentDocument`——只有同源才读得到，跨源抛异常就跳过。
const String kPaperProbeJs = r'''
(function () {
  var sel = '.questionLi, .TiMu, [data-qid], .question-item, .questionItem';
  // 超星整卷每道题都是 `.questionLi`，答案卡里另有一个带 `data-qid` 的节点，
  // 用合并选择器数会多出 1（真机实测 49 道题数成 50）。有 `.questionLi` 就只数它。
  var countIn = function (doc) {
    try {
      var q = doc.querySelectorAll('.questionLi').length;
      return q > 0 ? q : doc.querySelectorAll(sel).length;
    } catch (e) { return 0; }
  };
  var bestUrl = '', bestN = 0, visited = 0;
  // 课程中间页 → 作业子页有时还套一层，递归两层足够；跨源读不到就跳过。
  var scan = function (doc, depth) {
    if (!doc || visited > 40 || depth > 3) return;
    visited++;
    var frames;
    try { frames = doc.querySelectorAll('iframe, frame'); } catch (e) { return; }
    for (var i = 0; i < frames.length; i++) {
      var d = null;
      try { d = frames[i].contentDocument; } catch (e2) { d = null; }
      if (!d) continue;
      var n = countIn(d);
      if (n > bestN) {
        var u = '';
        try { u = frames[i].contentWindow.location.href || ''; } catch (e4) { u = ''; }
        if (!u) { u = frames[i].src || ''; }
        bestN = n; bestUrl = u;
      }
      scan(d, depth + 1);
    }
  };
  try {
    var top = countIn(document);
    var phone = /\/work\/phone\//.test(location.href) ||
        !!document.querySelector('input[onclick="jump()"]');
    scan(document, 0);
    // 「待重做」卷：页头有「未达到及格线，请重做」时点选项只高亮不选中，
    // 隐藏域也不写值（2026-12-01 真机）。识别出来好劝用户先点「重做」。
    var txt = (document.body && document.body.innerText) || '';
    var redo = /未达到及格线|请重做/.test(txt);
    return JSON.stringify({
      url: location.href, title: document.title,
      count: top, phone: phone, frameCount: bestN, frameUrl: bestUrl,
      redo: redo
    });
  } catch (e) {
    return JSON.stringify({error: '' + e, count: 0, phone: false,
      frameCount: 0, frameUrl: ''});
  }
})();
''';

/// 一次探测的结果。字段缺失一律按 0 / 空串处理——页面没加载完时就是这样。
class PaperProbe {
  const PaperProbe({
    this.count = 0,
    this.phone = false,
    this.frameCount = 0,
    this.frameUrl = '',
    this.redo = false,
  });

  /// 顶层文档里的题目容器数。
  final int count;

  /// 是不是手机版单题页（路径或 `jump()` 按钮）。
  final bool phone;

  /// 同源 iframe 里题数最多的那个文档有多少题。
  final int frameCount;

  /// 那个 iframe 的地址（绝对地址，取自 `contentWindow.location.href`）。
  final String frameUrl;

  /// 这一页是「待重做」状态（页头写着「未达到及格线，请重做」）。
  /// 这种卷子点选项只高亮不选中，得先在页面里点「重做」才开始作答。
  final bool redo;

  /// 顶层文档就是整卷：至少 2 道题同时渲染，且不在手机页。
  bool get looksFull => !phone && count >= 2;

  /// 整卷在子页面里：至少 2 道题，且有可打开的地址。
  bool get paperInFrame => frameCount >= 2 && frameUrl.isNotEmpty;
}

/// 解析探测结果；不是 JSON 对象时返回全零（等同「没读到题」）。
PaperProbe parsePaperProbe(String? raw) {
  if (raw == null) return const PaperProbe();
  final int count = _intField(raw, 'count');
  final int frameCount = _intField(raw, 'frameCount');
  return PaperProbe(
    count: count,
    phone: raw.contains('"phone":true'),
    frameCount: frameCount,
    frameUrl: _stringField(raw, 'frameUrl'),
    redo: raw.contains('"redo":true'),
  );
}

int _intField(String raw, String key) {
  final Match? m = RegExp('"$key"\\s*:\\s*(\\d+)').firstMatch(raw);
  return m == null ? 0 : (int.tryParse(m.group(1)!) ?? 0);
}

String _stringField(String raw, String key) {
  final Match? m =
      RegExp('"$key"\\s*:\\s*"((?:[^"\\\\]|\\\\.)*)"').firstMatch(raw);
  if (m == null) return '';
  return m.group(1)!.replaceAll('\\/', '/').replaceAll('\\"', '"');
}

/// 从探测结果里取渲染出的题目数量；解析不出来当 0。
///
/// 单独拆出来是为了让界面能说「探测到 0 道题」而不是只给一句结论——
/// 3004 错误页与「整卷渲染了但只渲染出一道」在 DOM 上都是 0，但用户看到
/// 数字才知道该怀疑什么。
int paperProbeCount(String? raw) => parsePaperProbe(raw).count;

/// 判定探测结果：整卷要「至少 2 道题同时渲染」且不在手机页。
bool paperProbeLooksFull(String? raw) => parsePaperProbe(raw).looksFull;

