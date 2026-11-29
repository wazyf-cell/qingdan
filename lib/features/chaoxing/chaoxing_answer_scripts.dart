/// 学习通答题页注入的三段 JS（字符串常量，随包走，不落资产文件）。
///
/// 选择器与保存握手**全部照抄 MultiAI-Answer-cx 的 `chaoxing-autofill/SKILL.md`
/// 实测记录**（作业 4 份 + 考试 1 场跑通），不是猜的：
///  - 题容器 `.questionLi[data=<qid>]`；作业页 `#question<qid>`，考试预览 `#sigleQuestionDiv_<qid>`；
///  - 题型：作业看 `typename` 属性，考试预览看 `input[name="typeName<qid>"]`；
///  - 选项字母以 `span[class*="num_option"]` 的 `data` 为准（randomOptions 会打乱显示）；
///  - `addChoice` 是 toggle 语义，所以填充前先读选中态，已对就跳过（幂等）；
///  - 考试预览的保存是全局单把手 `submitAjaxHandle`，每个动作后必须串行等它置空。
library;

/// 提取全部题目，返回 JSON 字符串。
///
/// **必须是 IIFE**：`extract()` 走 `evaluateJavascript(source:)`，那里只接受
/// 表达式，顶层 `return` 会直接语法错误（真机实测：返回空 → 0 题）。
/// 注入后在页面里同步执行，串成 `(function(){ … return JSON.stringify(…) })()`。
const String kExtractQuestionsJs = r'''
(function () {
const qs = Array.prototype.slice.call(document.querySelectorAll('.questionLi'));
return JSON.stringify(qs.map(function (q, idx) {
  var idAttr = q.getAttribute('data') || '';
  var qid = idAttr || (q.id || '').replace('sigleQuestionDiv_', '').replace('question', '');
  var typeName = q.getAttribute('typename') || '';
  if (!typeName) {
    var tn = document.querySelector('input[name="typeName' + qid + '"]');
    if (tn && tn.value) typeName = tn.value;
  }
  var stemEl = q.querySelector('h3.mark_name');
  var stem = stemEl ? stemEl.textContent.replace(/\s+/g, ' ').trim() : '';
  var opts = Array.prototype.slice.call(
      q.querySelectorAll('.stem_answer .answerBg, .stem_answer .hoverDiv'));
  var options = opts.map(function (o) {
    var sp = o.querySelector('span[class*="num_option"]');
    var txtEl = o.querySelector('.answer_p');
    var t = txtEl ? txtEl.textContent : o.textContent;
    return {
      letter: sp ? (sp.getAttribute('data') || '') : '',
      text: (t || '').replace(/\s+/g, ' ').trim()
    };
  }).filter(function (o) { return o.letter; });
  var imgs = Array.prototype.slice.call(
      q.querySelectorAll('h3.mark_name img, .stem_answer img'))
    .map(function (i) { return i.src; })
    .filter(function (s) { return s && /^https?:/.test(s); })
    .slice(0, 3);
  return { index: idx + 1, qid: qid, type: typeName, stem: stem, options: options, images: imgs };
}));
})()
''';

/// 填充一题（异步）：args 里传 `payload`（JSON 字符串：qid / type / letters / blanks）。
/// 返回 JSON：{ ok, detail, clicked, filled, current }。
const String kFillOneQuestionJs = r'''
const p = typeof payload === 'string' ? JSON.parse(payload) : payload;
const sleep = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); };
const qid = String(p.qid);
const cont = document.getElementById('sigleQuestionDiv_' + qid)
  || document.getElementById('question' + qid)
  || document.querySelector('.questionLi[data="' + qid + '"]');
if (!cont) { return JSON.stringify({ ok: false, detail: '找不到题目容器' }); }

const waitSave = async function () {
  const t0 = Date.now();
  while (!window.submitAjaxHandle && Date.now() - t0 < 1500) { await sleep(60); }
  if (!window.submitAjaxHandle) { return 'no-submit'; }
  while (window.submitAjaxHandle && Date.now() - t0 < 9000) { await sleep(80); }
  return window.submitAjaxHandle ? 'timeout' : 'done';
};

const opts = Array.prototype.slice.call(
    cont.querySelectorAll('.stem_answer .answerBg, .stem_answer .hoverDiv'));
const isSelected = function (o) {
  return !!o.querySelector('span.check_answer') || /('|\s|^)check_answer('|\s|$)/.test(o.className);
};
const letterOf = function (o) {
  const s = o.querySelector('span[class*="num_option"]');
  return s ? (s.getAttribute('data') || '') : '';
};
const findOpt = function (wanted) {
  const w = String(wanted).toLowerCase();
  for (let i = 0; i < opts.length; i++) {
    if (letterOf(opts[i]).toLowerCase() === w) { return opts[i]; }
  }
  // 字母对不上时按选项文本兜底（判断题 data=true/false 但答案写了「对/正确」）。
  const norm = function (s) { return String(s || '').replace(/[\s\p{P}]/gu, '').toLowerCase(); };
  const target = norm(wanted);
  if (target) {
    for (let i = 0; i < opts.length; i++) {
      const txtEl = opts[i].querySelector('.answer_p');
      if (norm(txtEl ? txtEl.textContent : opts[i].textContent) === target) { return opts[i]; }
    }
  }
  return null;
};

let clicked = 0;
let filled = 0;

if (p.type === 'blank') {
  const blanks = p.blanks || [];
  for (let n = 0; n < blanks.length; n++) {
    const id1 = 'answerEditor' + qid + (n + 1);
    let ta = document.getElementById(id1);
    if (!ta && n === 0) { ta = document.getElementById('answer' + qid); }
    if (!ta) { continue; }
    const ed = (window.UE && UE.getEditor) ? UE.getEditor(ta.id) : null;
    if (ed) { ed.setContent(String(blanks[n])); ed.sync(); }
    else {
      ta.value = String(blanks[n]);
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      ta.dispatchEvent(new Event('change', { bubbles: true }));
    }
    filled++;
  }
  // 每题若有独立「保存」按钮，点一次；没有就走 waitSave 兜底。
  const saveBtn = cont.querySelector('[onclick*="saveQuestion"], .saveQuestion, a.saveQuestion');
  if (saveBtn) { saveBtn.click(); await waitSave(); }
  const hid = document.getElementById('answer' + qid);
  return JSON.stringify({ ok: filled > 0, detail: '填空写入 ' + filled + ' 空',
    clicked: 0, filled: filled, current: hid ? hid.value : '' });
}

const letters = (p.letters || []).map(function (x) { return String(x); });
const want = {};
letters.forEach(function (l) { want[l.toLowerCase()] = true; });

// 多选：确保目标全选、非目标全不选；单选/判断：目标选中即可（页面会替换）。
if (p.type === 'multiple') {
  for (let i = 0; i < opts.length; i++) {
    const o = opts[i];
    const on = isSelected(o);
    const should = !!want[letterOf(o).toLowerCase()];
    if (should && !on) { o.click(); clicked++; await waitSave(); }
    if (!should && on) { o.click(); clicked++; await waitSave(); }
  }
} else {
  for (let i = 0; i < letters.length; i++) {
    const o = findOpt(letters[i]);
    if (o && !isSelected(o)) { o.click(); clicked++; await waitSave(); }
  }
}

// 「点击 0 次」不等于失败：重跑时目标选项本来就已选中（addChoice 是 toggle，
// 幂等跳过正是预期）。只有目标选项存在却仍未选中，才算失败。
let satisfied = letters.length === 0;
if (!satisfied) {
  satisfied = true;
  for (let i = 0; i < letters.length; i++) {
    const o = findOpt(letters[i]);
    if (!o || !isSelected(o)) { satisfied = false; break; }
  }
}

const hid = document.getElementById('answer' + qid);
const cur = hid ? hid.value : '';
return JSON.stringify({
  ok: clicked > 0 || satisfied,
  detail: clicked > 0
    ? '点击 ' + clicked + ' 次'
    : (satisfied ? '已是目标状态，跳过点击' : '未找到目标选项：' + letters.join(',')),
  clicked: clicked,
  filled: 0,
  current: cur
});
''';

/// 定位到某题：滚动并短暂高亮。
const String kRevealQuestionJs = r'''
const qid = String(argsQid);
const el = document.getElementById('sigleQuestionDiv_' + qid)
  || document.getElementById('question' + qid)
  || document.querySelector('.questionLi[data="' + qid + '"]');
if (el) {
  el.scrollIntoView({ behavior: 'smooth', block: 'center' });
  const old = el.style.outline;
  el.style.outline = '3px solid #ffb300';
  setTimeout(function () { el.style.outline = old; }, 1600);
  return 'ok';
}
return 'not-found';
''';
