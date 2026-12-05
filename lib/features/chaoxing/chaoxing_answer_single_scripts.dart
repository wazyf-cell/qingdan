/// 单题页（学习通手机版 `work/phone/doHomeWork`）的四段 JS。
///
/// **选择器全部来自真机导出的页面本体**（2026-11-30，作业「新建作业 …」），
/// 不是猜的：
///  - 一页只渲染一题，题干在 `.ans-cc`，题型在 `h2.titType`（「1. 单选题」）；
///  - 选项是 `div.Answer`，里头 `span.choose[orichoice=<真实字母>]` 显示的是
///    打乱后的 A/B/C/D，选项文本在 `div#<真实字母>.centerSpan`；
///  - 选中态：页面给被点的行 `span.choose` 加 `checked`（同时给它加
///    「…已选择」的 aria-label），并把字母写进 `#answer<qid>` 隐藏域；
///  - 题号：`input#index` 是 **0 基**，qid 在 `input#questionId`，总数在
///    `ul.AnswerCard li.spancard` 里的「1/49」。
library;

/// 提取当前这一题。返回 JSON：{current,total,qid,url,questions:[…]}。
///
/// 必须是 IIFE：`evaluateJavascript(source:)` 只接受表达式。
///
/// **一页可能有多种模板**（2026-12-01 用「逐页留档」把整卷 49 页抓全后核对）：
///  ① 共用选项题（type=20）：`div.B-answer-ct` 每块是一小题，共用
///     `div.stem_answer .sremLI` 那组备选答案；
///  ② 阅读理解 / 共用题干（type 15/16/19）：每个 `ul.answerList` 是一小题，
///     选项是 `li > em[data=<真实字母>]`，选项文本在 `<cc>`；
///  ③ 单选 / 多选 / 判断：`div.Answer` 一行一个选项。单选与共用题干用
///     `.choose`，多选是 `.dxcheck`，判断是 `.check` 且 `data=true|false`；
///  ④ 填空 / 简答 / 名词解释：没有选项，只有 UEditor。
/// 三者按顺序判定，命中即返回，互不干扰。
const String kExtractSingleQuestionJs = r'''
(function () {
  var norm = function (s) { return String(s || '').replace(/\s+/g, ' ').trim(); };
  var text = function (el) { return norm(el ? (el.innerText || el.textContent) : ''); };
  var qsa = function (sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); };
  var attr = function (el, k) { return el ? String(el.getAttribute(k) || '') : ''; };
  var val = function (sel) { var el = document.querySelector(sel); return el ? String(el.value || '') : ''; };

  var qid = val('input#questionId') || val('input[name="questionId"]');
  var idxRaw = val('input#index');
  if (idxRaw === '') { idxRaw = val('input[name="index"]'); }
  var idx = parseInt(idxRaw, 10);
  var cur = isNaN(idx) ? 0 : idx + 1;

  var total = 0;
  var card = document.querySelector('ul.AnswerCard');
  var m = /(\d{1,3})\s*[\/／]\s*(\d{1,3})/.exec(text(card) || text(document.body));
  if (m) { total = parseInt(m[2], 10); if (!cur) { cur = parseInt(m[1], 10); } }

  var focus = document.querySelector('.focusSpan');
  var label = attr(focus, 'aria-label') || text(focus);
  label = norm(label).replace(/^\s*\d+\s*[.、．]\s*/, '');
  if (!label) {
    label = text(document.querySelector('h2.titType')).replace(/^\s*\d+\s*[.、．]\s*/, '');
  }

  var box = document.querySelector('.pad30') || document.querySelector('.wid750');
  var imgs = qsa('img', box || document)
    .filter(function (i) { return !/noimg/.test(String(i.className || '')); })
    .map(function (i) { return i.src; })
    .filter(function (s) { return s && /^https?:|^data:image/.test(s); })
    .slice(0, 5);

  var out = [];
  var push = function (o) { if (o.qid || o.stem || o.options.length) { out.push(o); } };
  var done = function () {
    return JSON.stringify({ current: cur, total: total, url: location.href, questions: out });
  };

  // ① 共用选项题：小题在 .B-answer-ct，备选答案在 .stem_answer .sremLI
  var bct = qsa('.B-answer-ct');
  if (bct.length) {
    var shared = qsa('.stem_answer .sremLI').map(function (li) {
      var n = li.querySelector('.numSpan');
      var t = li.querySelector('.p_wid805') || li;
      return {
        letter: norm(n ? n.textContent : '').replace(/[.、．]/g, ''),
        text: text(t)
      };
    });
    var head = text(document.querySelector('.ans-cc'));
    bct.forEach(function (b, i) {
      push({
        index: cur || 1, qid: qid, scope: String(i + 1), type: '单选题',
        stem: text(b.querySelector('.B-tit')) + (head ? '（' + head + '）' : ''),
        options: shared, images: imgs
      });
    });
    return done();
  }

  // ② 阅读理解 / 共用题干：每个 ul.answerList 是一小题
  var lists = qsa('ul.answerList');
  if (lists.length) {
    var passage = text(document.querySelector('.stem .ans-cc'));
    lists.forEach(function (ul, i) {
      var hd = ul.querySelector('li.ignoreli');
      var subStem = hd ? text(hd.querySelector('.ans-cc')) : '';
      var subType = hd ? text(hd.querySelector('span')).replace(/^\(\d+\)\s*/, '') : '';
      var opts = qsa('li', ul)
        .filter(function (li) { return !!li.querySelector('em[data]'); })
        .map(function (li) {
          var em = li.querySelector('em[data]');
          return { letter: norm(attr(em, 'data')), text: text(li.querySelector('cc') || li) };
        });
      push({
        index: cur || 1, qid: qid, scope: String(i + 1), type: subType || '单选题',
        stem: (passage ? passage + '\n' : '') + subStem, options: opts, images: imgs
      });
    });
    if (out.length) return done();
  }

  // ③ 单选 / 多选 / 判断：div.Answer 一行一个选项
  var opts = [];
  qsa('div.Answer').forEach(function (r) {
    var sp = r.querySelector('.choose') || r.querySelector('.dxcheck') || r.querySelector('.check');
    if (!sp) { return; }
    var letter = norm(attr(sp, 'orichoice'));
    var data = norm(attr(sp, 'data'));
    if (!letter) { letter = (data === 'true' || data === 'false') ? data : text(sp); }
    var txtEl = r.querySelector('.centerSpan') || r.querySelector('p') || r;
    opts.push({ letter: letter, text: text(txtEl) });
  });
  // 选项文本已进 options，题干里去掉重复的部分，避免模型把选项当题干。
  var stemEl = document.querySelector('.ans-cc');
  var stem = stemEl ? text(stemEl) : '';
  opts.forEach(function (o) { if (o.text) { stem = stem.split(o.text).join(' '); } });
  push({
    index: cur || 1, qid: qid, scope: '', type: label,
    stem: norm(stem), options: opts, images: imgs
  });
  return done();
})()
''';

/// 点「下一题」。
///
/// 页面自己的 `getTheNextQuestion` 会先 ajax 存盘、再整页跳转——跳转会销毁
/// JS 上下文，等它返回只会等到超时。所以这里点完立刻返回「已点」，真正是否
/// 前进由 Dart 侧轮询新的 `#questionId` / `#index` 判定。
const String kNextSingleQuestionJs = r'''
const sleep = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); };
const qsa = function (sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); };
const state = function () {
  var q = document.getElementById('questionId');
  var i = document.getElementById('index');
  return {
    qid: q ? String(q.value || '') : '',
    index: i ? parseInt(i.value, 10) : -1
  };
};
const before = state();
// 关键：第 2 题起页面会多出一个「上一题」，它同样是
// `getTheNextQuestion(this, -1)` —— 只按函数名取第一个会点到「上一题」，
// 于是每题都在往回翻（真机踩过：2/49 之后一路退回 1/49）。必须看第二个参数 > 0。
const nextBtn = function (el) {
  const oc = String(el.getAttribute('onclick') || '');
  const m = /getTheNextQuestion\s*\(\s*[^,]+,\s*(-?\d+)\s*\)/.exec(oc);
  return !!m && parseInt(m[1], 10) > 0;
};
const li = qsa('ul.AnswerCard li').filter(nextBtn)[0]
  || qsa('[onclick*="getTheNextQuestion"]').filter(nextBtn)[0];
if (!li) {
  return JSON.stringify({ changed: false, fired: false, detail: '没找到「下一题」', before: before, after: before });
}
try {
  li.click();
} catch (e) {
  return JSON.stringify({ changed: false, fired: false, detail: '点击异常：' + e, before: before, after: before });
}
await sleep(200);
return JSON.stringify({
  changed: true, fired: true, detail: '已点「下一题」，等待页面跳转',
  before: before, after: state()
});
''';

/// 点「上一题」（诊断遍历用）。
///
/// 与「下一题」同一个 `getTheNextQuestion`，只是第二个参数为负。
///
/// 顺带纠正一条早先写错的结论：`index` **可以**直达（2026-12-01 49 页夹具
/// 41/41 一致），改写 URL 是能换题的。但它**不能替代**这个按钮——换页前的
/// 答案落库由 `getTheNextQuestion` 里的 `submitForm(true, cb)` 完成，
/// 直接改 URL 跳页不发这次保存，答案就丢了。
const String kPrevSingleQuestionJs = r'''
const sleep = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); };
const qsa = function (sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); };
const state = function () {
  var q = document.getElementById('questionId');
  var i = document.getElementById('index');
  return {
    qid: q ? String(q.value || '') : '',
    index: i ? parseInt(i.value, 10) : -1
  };
};
const before = state();
const prevBtn = function (el) {
  const oc = String(el.getAttribute('onclick') || '');
  const m = /getTheNextQuestion\s*\(\s*[^,]+,\s*(-?\d+)\s*\)/.exec(oc);
  return !!m && parseInt(m[1], 10) < 0;
};
const li = qsa('[onclick*="getTheNextQuestion"]').filter(prevBtn)[0]
  || qsa('ul.AnswerCard li').filter(prevBtn)[0];
if (!li) {
  return JSON.stringify({ changed: false, fired: false, detail: '没找到「上一题」', before: before, after: before });
}
try {
  li.click();
} catch (e) {
  return JSON.stringify({ changed: false, fired: false, detail: '点击异常：' + e, before: before, after: before });
}
await sleep(200);
return JSON.stringify({
  changed: true, fired: true, detail: '已点「上一题」，等待页面跳转',
  before: before, after: state()
});
''';

/// 答题卡兜底。
///
/// 手机版作业页的答题卡是 `li.spancard` → `answerSheet()`，它**整页跳转**到
/// `gotoWorkAnswerSheet`，跳过去就离开了答题上下文。所以这里只认弹层式答题卡，
/// 找不到就如实返回「不可用」，绝不点会离开本页的入口。
const String kJumpAnswerCardJs = r'''
const sleep = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); };
const text = function (el) { return String(el ? (el.innerText || el.textContent) : '').replace(/\s+/g, ' ').trim(); };
const qsa = function (sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); };
const vis = function (el) { return !!el && !!(el.offsetWidth || el.offsetHeight || el.getClientRects().length); };
const state = function () {
  var q = document.getElementById('questionId');
  var i = document.getElementById('index');
  return { qid: q ? String(q.value || '') : '', index: i ? parseInt(i.value, 10) : -1 };
};
const before = state();
const opens = qsa('.answerCardBox, #answerCard, .answerCardBtn, [onclick*="answerCard"]').filter(vis);
const popup = opens.filter(function (el) { return !/answerSheet|gotoWorkAnswerSheet/.test(String(el.getAttribute('onclick') || '')); })[0];
if (!popup) {
  return JSON.stringify({
    changed: false, picked: 0,
    detail: '该页答题卡是整页跳转，已跳过',
    before: before, after: before
  });
}
try { popup.click(); } catch (e) {}
await sleep(500);
const items = qsa('.answerCardBox a, .answerCardBox li, #answerCard a, #answerCard li')
  .filter(function (el) { return vis(el) && /^\d{1,3}$/.test(text(el)); });
const picked = items.filter(function (el) {
  var n = parseInt(text(el), 10);
  return n > before.index + 1;
})[0];
if (!picked) {
  try { popup.click(); } catch (e) {}
  return JSON.stringify({ changed: false, picked: 0, detail: '答题卡里没有可跳的题', before: before, after: state() });
}
try { picked.click(); } catch (e) {}
await sleep(400);
return JSON.stringify({
  changed: true, picked: parseInt(text(picked), 10),
  detail: '已点答题卡第 ' + text(picked) + ' 题', before: before, after: state()
});
''';
