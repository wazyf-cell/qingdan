/// 答题页的两段辅助脚本：清空一题、定位到某题（M7.1）。
///
/// 与 `chaoxing_answer_scripts.dart` 分开，是为了两份文件都不超过 300 行；
/// 选择器与保存握手同样照 MultiAI 的实测契约，不另起一套。
library;

/// 清空一题（异步）：args 里传 `payload`（JSON：qid）。
///
/// 走**页面自己的**清空逻辑，不做 DOM 硬删：选择题对已选中的选项再点一次
/// （`addChoice` 是 toggle），填空题把 UEditor 内容置空后点该题的保存。
/// 返回 JSON：{ ok, detail, clicked, cleared }。
const String kClearOneQuestionJs = r'''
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
const isSelected = function (o) {
  return !!o.querySelector('span.check_answer') || /('|\s|^)check_answer('|\s|$)/.test(o.className);
};

const opts = Array.prototype.slice.call(
    cont.querySelectorAll('.stem_answer .answerBg, .stem_answer .hoverDiv'));
let clicked = 0;
for (let i = 0; i < opts.length; i++) {
  if (!isSelected(opts[i])) { continue; }
  opts[i].click();  // toggle：再点一次即取消
  clicked++;
  await waitSave();
}

// 填空：UEditor 有实例走 setContent，否则退回原生 textarea。
let cleared = 0;
const areas = Array.prototype.slice.call(
    cont.querySelectorAll('textarea[id^="answerEditor"], textarea[id^="answer"]'));
for (let i = 0; i < areas.length; i++) {
  const ta = areas[i];
  const ed = (window.UE && UE.getEditor) ? UE.getEditor(ta.id) : null;
  const had = ed ? true : !!(ta.value && ta.value.length);
  if (ed) { ed.setContent(''); ed.sync(); cleared++; continue; }
  if (had) {
    ta.value = '';
    ta.dispatchEvent(new Event('input', { bubbles: true }));
    ta.dispatchEvent(new Event('change', { bubbles: true }));
    cleared++;
  }
}
if (cleared > 0) {
  const saveBtn = cont.querySelector('[onclick*="saveQuestion"], .saveQuestion, a.saveQuestion');
  if (saveBtn) { saveBtn.click(); await waitSave(); }
}

return JSON.stringify({
  ok: true,
  detail: '取消选中 ' + clicked + ' 个、清空 ' + cleared + ' 个空',
  clicked: clicked,
  cleared: cleared
});
''';

/// 定位到某题：滚动并短暂高亮。
const String kRevealQuestionJs = r'''
const qid = String(argsQid);
const scope = (typeof argsScope === 'string') ? argsScope : '';
let el = null;
if (scope) {
  // 复合题小题：按 span 的 qid 找它所在的那一行。
  const spans = document.querySelectorAll('span[class*="num_option"][qid]');
  for (let i = 0; i < spans.length; i++) {
    if (spans[i].getAttribute('qid') === scope) {
      el = spans[i].closest('.hoverDiv, .answerBg') || spans[i].parentElement;
      break;
    }
  }
}
if (!el) {
  el = document.getElementById('sigleQuestionDiv_' + qid)
    || document.getElementById('question' + qid)
    || document.querySelector('.questionLi[data="' + qid + '"]');
}
if (el) {
  el.scrollIntoView({ behavior: 'smooth', block: 'center' });
  const old = el.style.outline;
  el.style.outline = '3px solid #ffb300';
  setTimeout(function () { el.style.outline = old; }, 1600);
  return 'ok';
}
return 'not-found';
''';
