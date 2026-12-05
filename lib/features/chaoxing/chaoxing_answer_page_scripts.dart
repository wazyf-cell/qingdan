/// 答题页的两段辅助脚本：清空一题、定位到某题（M7.1）。
///
/// 单题页（`work/phone/doHomeWork`）的真实结构见
/// `chaoxing_answer_single_scripts.dart` 的文件头；这里的选择器与它同源。
library;

/// 清空一题（异步）：args 里传 `payload`（JSON：qid）。
///
/// 只复位**页面自己的**选中态，不发任何请求：手机版交作业的落库发生在
/// 「下一题 / 交卷」时的 `submitForm`，所以这里把 `span.choose.checked` 摘掉、
/// 把 `#answer<qid>` 隐藏域置空就够了。整卷页（`.questionLi`）走老逻辑。
/// 返回 JSON：{ ok, detail, clicked, cleared }。
const String kClearOneQuestionJs = r'''
const p = typeof payload === 'string' ? JSON.parse(payload) : payload;
const qid = String(p.qid);
const qsa = function (sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); };
const text = function (el) { return String(el ? (el.innerText || el.textContent) : '').replace(/\s+/g, ' ').trim(); };

let cleared = 0;
let clicked = 0;

// 1) 单题页：选项行 div.Answer > span.choose[orichoice]
const singleRows = qsa('div.Answer').filter(function (r) { return !!r.querySelector('.choose'); });
if (singleRows.length) {
  singleRows.forEach(function (r) {
    const sp = r.querySelector('.choose');
    if (/\bchecked\b/.test(String(sp.className || ''))) {
      sp.classList.remove('checked');
      clicked++;
    }
  });
  const hid = (qid ? document.getElementById('answer' + qid) : null)
    || document.querySelector('input.answerInput');
  if (hid && hid.value !== '') { hid.value = ''; cleared++; }
}

// 2) 整卷页/考试预览：走页面自己的 toggle 逻辑取消选中。
//    复合题小题的容器 id 是主 qid（`sigleQuestionDiv_106`），小问 qid
//    （`106a`）只挂在 span 上——按 qid 找不到容器时从 span 往上找，
//    否则这一小题会被当成「页面没有这题」，清不掉。
let cont = document.getElementById('sigleQuestionDiv_' + qid)
  || document.getElementById('question' + qid)
  || document.querySelector('.questionLi[data="' + qid + '"]');
let scopedRows = null;
if (!cont) {
  const spans = qsa('span[class*="num_option"][qid]');
  for (let i = 0; i < spans.length; i++) {
    if (spans[i].getAttribute('qid') !== qid) continue;
    const row = spans[i].closest('.hoverDiv, .answerBg');
    if (!row) break;
    cont = row.closest('[id^="sigleQuestionDiv_"]') || row.parentElement;
    scopedRows = qsa('.stem_answer .hoverDiv, .stem_answer .answerBg', cont)
      .filter(function (o) {
        const sp = o.querySelector('span[class*="num_option"]');
        return !!sp && sp.getAttribute('qid') === qid;
      });
    break;
  }
}
if (cont) {
  const optRows = scopedRows || qsa('.stem_answer .answerBg, .stem_answer .hoverDiv', cont);
  const isOn = function (o) {
    return !!o.querySelector('span.check_answer')
      || /('|\s|^)(check_answer|selected)('|\s|$)/.test(String(o.className || ''));
  };
  // 多选的选项点击是「先读页面存储再改」，而存储是异步落库的（真机
  // `submitAjaxHandle`，夹具 500ms）：连点两下，第二下读到的还是旧值，
  // 会把第一下清掉的选项又加回来——真机 2026-12-05 验收「第 2 题清不掉」。
  // 所以逐下点、每下等落库稳定再点下一下（最多 8 下，异常页面不会死循环）。
  const sleep = function (ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); };
  let guard = 0;
  while (guard < 8) {
    const on = optRows.filter(isOn)[0];
    if (!on) break;
    try { on.click(); clicked++; } catch (e) { break; }
    guard++;
    if (optRows.filter(isOn).length && guard < 8) {
      await sleep(560);
    }
  }
  // 页面自己的 toggle 落库是异步的（真机是 `submitAjaxHandle`，夹具 500ms）：
  // 连点两三个选项时后一下可能读到还没落库的旧值，多选会出现「越清越多」。
  // 真机 2026-12-05 验收：清空重答后第 2 题还亮着 A、第 4 题还留着字。
  // 清完把可见态与隐藏域再强制归零一次——提交读的是隐藏域，界面看的是这些 class。
  optRows.forEach(function (o) {
    const had = o.querySelector('span.check_answer')
      || /('|\s|^)(check_answer|selected)('|\s|$)/.test(String(o.className || ''));
    o.classList.remove('selected');
    o.classList.remove('check_answer');
    const mark = o.querySelector('span.check_answer');
    if (mark && mark.parentNode === o) { o.removeChild(mark); }
    if (had) cleared++;
  });
  qsa('input[id^="answer"]', cont).forEach(function (hid) {
    if (hid.value !== '') { hid.value = ''; cleared++; }
  });
  // 填空：真机是 textarea，夹具也是；顺带兜住 input[type=text]（第 3 段跳过 INPUT）。
  qsa('textarea[id^="answerEditor"], textarea[id^="answer"], input[type=text]', cont).forEach(function (ta) {
    const ed = (window.UE && UE.getEditor) ? UE.getEditor(ta.id) : null;
    if (ed && ed.setContent) { ed.setContent(''); if (ed.sync) { ed.sync(); } cleared++; return; }
    if (ta.value) {
      ta.value = '';
      ta.dispatchEvent(new Event('input', { bubbles: true }));
      ta.dispatchEvent(new Event('change', { bubbles: true }));
      cleared++;
    }
  });
  // 选择题靠点击就顺带落库了；填空/简答不是——只清 DOM 的话，页面自己的存储
  // （真机是服务端，夹具是 localStorage）里还留着旧答案，刷新就回来。
  // 页面若有自己的保存入口就调一次，把「空了」也落下去；没有就只清 DOM。
  try {
    if (typeof saveQuestion === 'function') { saveQuestion(qid); }
  } catch (e) {}
}

// 3) 单题页的简答/填空：清掉可见编辑区。
qsa('textarea, input[type=text], [contenteditable="true"]').forEach(function (el) {
  if (el.disabled || el.readOnly) { return; }
  if (el.tagName === 'INPUT') { return; }
  const ed = (window.UE && UE.getEditor && el.id) ? UE.getEditor(el.id) : null;
  if (ed && ed.setContent) { ed.setContent(''); if (ed.sync) { ed.sync(); } cleared++; return; }
  if (el.isContentEditable ? text(el) !== '' : !!el.value) {
    if (el.isContentEditable) { el.innerHTML = ''; } else { el.value = ''; }
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    cleared++;
  }
});

return JSON.stringify({
  ok: true,
  detail: '复位选中 ' + clicked + ' 处、清空 ' + cleared + ' 处',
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
// 单题页没有上面那些容器，整页就是一道题。
if (!el) { el = document.querySelector('.pad30'); }
if (el) {
  el.scrollIntoView({ behavior: 'smooth', block: 'start' });
  const old = el.style.outline;
  el.style.outline = '3px solid #ffb300';
  setTimeout(function () { el.style.outline = old; }, 1600);
  return 'ok';
}
return 'not-found';
''';
