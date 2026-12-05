/// 填写脚本的公共前段：解析 payload、四类选择器工具、选中态判定、
/// Zepto tap 兜底、隐藏域读取、判断题归一。
///
/// 单独成文件只为守住「单份源码 ≤300 行」；它本身不是一个完整脚本，
/// 必须和 `kFillSingleQuestionJs` 的模板分支拼起来用
/// （见 `chaoxing_answer_fill_scripts.dart`）。
library;

/// 拼在 `kFillSingleQuestionJs` 最前面的公共 JS 段。
const String kFillPreludeJs = r'''

const p = typeof payload === 'string' ? JSON.parse(payload) : payload;
const sleep = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); };
const text = function (el) { return String(el ? (el.innerText || el.textContent) : '').replace(/\s+/g, ' ').trim(); };
const qsa = function (sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); };
const vis = function (el) { return !!el && !!(el.offsetWidth || el.offsetHeight || el.getClientRects().length); };
// 比对用：去掉空白与标点、统一小写。「A」「a」「Ａ」都要能对上。
const norm = function (s) { return String(s || '').replace(/[\s\p{P}]/gu, '').toLowerCase(); };
const cls = function (el) { return ' ' + String((el && el.className) || '') + ' '; };
const SEL = / (checked|dxchecked|check_answer|cur|active|selected) /;

const qid = String(p.qid || '');
const want = (p.letters || [])
  .map(function (x) { return String(x).trim(); })
  .filter(function (x) { return x !== ''; });
const blanks = (p.blanks || []).map(function (x) { return String(x); });
const multi = p.type === 'multiple';
const isJudge = p.judge === true || p.type === 'judge';

const res = function (ok, detail, clicked, filled, current) {
  return JSON.stringify({
    ok: !!ok, detail: String(detail || ''),
    clicked: clicked || 0, filled: filled || 0, current: String(current || '')
  });
};
// 选中态以 class 为准：四种模板的页面 handler 都会加 class，aria-label 只是
// 给读屏用的装饰。只有当整组都没有 class 时才退回 aria-label——真机踩过的坑：
// 上一轮留下的「已选择」aria 文案会让人误判成「已经选好了」而跳过点击。
const makeSel = function (all) {
  return function (el) {
    if (!el) { return false; }
    if (SEL.test(cls(el))) { return true; }
    const anyClass = all.some(function (x) { return SEL.test(cls(x)); });
    if (anyClass) { return false; }
    return /已选/.test(String(el.getAttribute ? (el.getAttribute('aria-label') || '') : ''));
  };
};
// 共用选项页的 handler 挂在 **Zepto 的 .tap** 上（只认 touchstart/touchend），
// 合成 click 不触发——真机就是这样「点了等于没点」。所以除了 click 再补一次
// 真正的 touch 序列；仍不生效时由调用方直接改 DOM 并调页面自己的同步函数。
const fireTap = function (el) {
  try { el.click(); } catch (e) {}
  try {
    if (typeof Touch === 'function' && typeof TouchEvent === 'function') {
      const t = new Touch({ identifier: 1, target: el, clientX: 1, clientY: 1 });
      el.dispatchEvent(new TouchEvent('touchstart',
        { bubbles: true, cancelable: true, touches: [t], changedTouches: [t] }));
      el.dispatchEvent(new TouchEvent('touchend',
        { bubbles: true, cancelable: true, touches: [], changedTouches: [t] }));
    }
  } catch (e) {}
};

// 选择题的点击全靠页面自己的 jQuery handler（绑定在 `div.Answer` 上）。
// 换页后脚本可能还没跑完，填写脚本就先注入了——此时点击是**空点**。
// 2026-12-02 真机：点答题后自动开跑，换页与注入挨得太近，第 6、11 题都空点。
const waitJq = async function () {
  for (let i = 0; i < 12; i++) {
    if (typeof window.jQuery === 'function') { return true; }
    await sleep(100);
  }
  return typeof window.jQuery === 'function';
};

// 点击后一律给 DOM 时间反应：页面自己的 handler 是同步加 class，
// 但判断题的隐藏域与 UEditor 的 sync 是异步的。
const clickIt = async function (el) {
  if (!el) { return false; }
  try { el.click(); } catch (e) { return false; }
  await sleep(140);
  return true;
};

// 空点兜底：照页面 handler 的**语义**直接落 DOM。
//
// 页面 `$(".Answer").click(...)` 做的就是三件事：清同组 class → 给自己加
// class → 把真字母写进 `#<data>` 隐藏域（再调 `changeAnswered()`）。照抄不会
// 和它的校验打架，而「隐藏域是空的」正是页面判「没作答」、卡住「下一题」
// 的原因（2026-12-02 真机第 11 题就卡在这里，第 12–49 题因此整段没填）。
//
// 判断题不写隐藏域：它的 `data` 是 true/false 而不是 `answer<qid>`，写错就是
// 错误答案，宁可只亮 class 交给用户核对。
const hardSelect = function (sp, group, isMulti) {
  if (!sp) { return false; }
  const id = String(sp.getAttribute('data') || '');
  const letter = String(sp.getAttribute('orichoice') || '').trim() || norm(text(sp));
  const sel = sp.classList.contains('dxcheck') ? 'dxchecked' : 'checked';
  if (!isMulti) {
    group.forEach(function (x) {
      if (!x || x === sp) { return; }
      x.classList.remove('checked');
      x.classList.remove('dxchecked');
    });
  }
  sp.classList.add(sel);
  if (id) {
    const inp = document.getElementById(id) ||
      document.querySelector('input[name="answer' + id + '"]');
    if (inp) {
      if (isMulti) {
        const cur = String(inp.value || '');
        if (letter && cur.indexOf(letter) < 0) { inp.value = cur + letter; }
      } else if (letter) {
        inp.value = letter;
      }
    }
  }
  try { if (typeof changeAnswered === 'function') { changeAnswered(); } } catch (e) {}
  return true;
};

// 隐藏答案域：多选题、判断题、简答的存法各不相同（同一页只会命中一个）。
const readStore = function () {
  if (!qid) { return ''; }
  const a = document.getElementById('answers' + qid);
  if (a && String(a.value || '') !== '') { return String(a.value); }
  const b = document.querySelector('input[name="answer' + qid + '"]');
  if (b && String(b.value || '') !== '') { return String(b.value); }
  const c = document.getElementById('answerEditor');
  return c ? String(c.value || '') : '';
};

// 判断题：模型的答案可能来自「对/错」也可能来自「A/B」，都要归一到 true/false。
const YES = ['对', '正确', '是', 'true', '√', 't', 'y', 'yes', 'a'];
const NO = ['错', '错误', '否', 'false', '×', 'f', 'n', 'no', 'b'];
const pick = function (w) {
  const x = norm(w);
  if (YES.indexOf(x) >= 0) { return 'yes'; }
  if (NO.indexOf(x) >= 0) { return 'no'; }
  return '';
};

''';
