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
const String kExtractQuestionsJs = r'''
(function () {
const norm = function (s) { return String(s || '').replace(/\s+/g, ' ').trim(); };
const mapOpts = function (rows) {
  return rows.map(function (o) {
    var sp = o.querySelector('span[class*="num_option"]');
    var txtEl = o.querySelector('.answer_p');
    var t = txtEl ? txtEl.textContent : o.textContent;
    return { letter: sp ? (sp.getAttribute('data') || '') : '', text: norm(t) };
  }).filter(function (o) { return o.letter; });
};
const groupStem = function (row) {
  var box = row.parentElement;
  if (!box) return '';
  var t = norm(box.textContent);
  var kids = box.querySelectorAll('.answerBg, .hoverDiv');
  for (var i = 0; i < kids.length; i++) {
    var ot = norm(kids[i].textContent);
    if (ot) t = t.split(ot).join(' ');
  }
  return norm(t);
};
var out = [];
var qs = Array.prototype.slice.call(document.querySelectorAll('.questionLi'));
qs.forEach(function (q) {
  var idAttr = q.getAttribute('data') || '';
  var qid = idAttr || (q.id || '').replace('sigleQuestionDiv_', '').replace('question', '');
  var typeName = q.getAttribute('typename') || '';
  if (!typeName) {
    var tn = document.querySelector('input[name="typeName' + qid + '"]');
    if (tn && tn.value) typeName = tn.value;
  }
  var stemEl = q.querySelector('h3.mark_name');
  var stem = stemEl ? norm(stemEl.textContent) : '';
  var rows = Array.prototype.slice.call(
      q.querySelectorAll('.stem_answer .answerBg, .stem_answer .hoverDiv'));
  var imgs = Array.prototype.slice.call(
      q.querySelectorAll('h3.mark_name img, .stem_answer img'))
    .map(function (i) { return i.src; })
    .filter(function (s) { return s && /^https?:/.test(s); })
    .slice(0, 3);
  var groups = {};
  var order = [];
  rows.forEach(function (o) {
    var sp = o.querySelector('span[class*="num_option"]');
    var sc = sp ? (sp.getAttribute('qid') || '') : '';
    if (!sc || sc === qid) return;
    if (!groups[sc]) { groups[sc] = []; order.push(sc); }
    groups[sc].push(o);
  });
  if (!order.length) {
    out.push({ index: out.length + 1, qid: qid, scope: '', type: typeName,
      stem: stem, options: mapOpts(rows), images: imgs });
    return;
  }
  order.forEach(function (sc, k) {
    var rowsOf = groups[sc];
    var sub = groupStem(rowsOf[0]);
    out.push({
      index: out.length + 1, qid: qid, scope: sc,
      type: typeName,
      stem: stem + (sub ? ' ' + sub : ' （第 ' + (k + 1) + ' 小题）'),
      options: mapOpts(rowsOf), images: imgs
    });
  });
});
return JSON.stringify(out);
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

const allOpts = Array.prototype.slice.call(
    cont.querySelectorAll('.stem_answer .answerBg, .stem_answer .hoverDiv'));
// 复合题：一题下多个小题各有选项，必须按小题 qid 收窄，否则会点到别的
// 小题里同字母的选项（实测契约：span 的 qid = 主qid+小题uuid）。
const scope = (typeof p.scope === 'string') ? p.scope : '';
const opts = scope
  ? allOpts.filter(function (o) {
      const s = o.querySelector('span[class*="num_option"]');
      return s ? (s.getAttribute('qid') || '') === scope : false;
    })
  : allOpts;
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

// 偶发补偿（2026-12-02 HONOR 实测）：第 2 题点了 2 次页面却没进入选中态，
// 同一脚本重跑同题即成功——判定是页面保存握手偶发滞后。点击是幂等的
// （只点「未选中」的目标），补一轮不会把已选中的选项点掉；仍不中才判失败。
// 只补一轮，避免「待重做」页（点击只闪高亮、永远不选中）把耗时翻倍。
const missingLetters = function () {
  return letters.filter(function (l) {
    const o = findOpt(l);
    return !o || !isSelected(o);
  });
};
if (letters.length > 0 && missingLetters().length > 0) {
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
const cur = hid ? String(hid.value || '') : '';
// 2026-12-01 真机：整卷页处于「未达到及格线，请重做」时点选项只高亮、不选中，
// 旧的 `ok = clicked > 0 || satisfied` 会把这种空点报成成功（41 成功、页面零变化）。
// 现在只认「目标选项确实处于选中态」；隐藏域里已有该答案也算（页面自绘选中态时）。
const norm = function (x) { return String(x || '').toUpperCase().replace(/[^A-Z0-9]/g, ''); };
const curOk = letters.length > 0 && norm(cur).indexOf(norm(letters.join(''))) >= 0;
return JSON.stringify({
  ok: satisfied || curOk,
  detail: (satisfied || curOk)
    ? (clicked > 0 ? '点击 ' + clicked + ' 次' : '已是目标状态，跳过点击')
    : (clicked > 0
      ? '点击 ' + clicked + ' 次但页面没选中：这道题现在不能作答（试试点页面里的「重做」）'
      : '未找到目标选项：' + letters.join(',')),
  clicked: clicked,
  filled: 0,
  current: cur
});
''';
