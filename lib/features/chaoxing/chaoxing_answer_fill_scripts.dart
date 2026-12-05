/// 单题填写脚本：一页一题，但**每种题型的 DOM 完全不同**。
///
/// 选择器全部来自 2026-12-01 用「逐页留档」抓下的整卷 49 页 HTML
/// （`.tmp/allq/<stamp>/pages/`），不是猜的：
///  - 共用选项：`div.B-answer-ct` 每块一小问，选项是 `div.B-answerCon span[data]`，
///    选中态 `span.check_answer`；
///  - 阅读理解：`ul.answerList` 每块一小问，选项 `li > em[data=<真字母>]`，
///    选中态 `li.cur`；
///  - 多选：`div.Answer > span.dxcheck[orichoice]`，选中态 `.dxchecked`；
///  - 判断：`div.Answer > span.check[data=true|false]`，选中态 `.checked`；
///  - 单选：`div.Answer > span.choose[orichoice]`，选中态 `.checked`。
///
/// 填空 / 简答 / 名词解释没有选项，只有 UEditor：全局编辑器实例在
/// `window.UE.instants`（`UE.getEditor(id)` 也能拿），简答另有
/// `window.editor.ueditor`（Ext 组件）——两处都要试。
///
/// 只点选项、只写输入框，**绝不点「交卷 / 提交」**；落库靠页面自己的
/// 保存流程（「下一题」触发的 ajax）。
library;

import 'chaoxing_answer_fill_prelude.dart';

/// 填当前这一题。args 里传 `payload`（JSON 字符串）。
///
/// payload：`{qid, scope, type, judge, letters, blanks, essay}`
///  - `scope`：一页多小问时的小问序号（1 基），来自提取阶段的 `scope`；
///  - `type`：`single` / `multiple` / `blank`；
///  - `judge`：判断题标记（`A`/`对` 与 `B`/`错` 都要能落到 `data=true|false`）；
///  - `essay`：简答类，整段写进第一个编辑器。
///
/// 返回 JSON：`{ok, detail, clicked, filled, current}`。
const String kFillSingleQuestionJs =
    kFillPreludeJs +
    r'''// ① 共用选项题（type=20）：一页多小问，共用同一组备选答案。
const bct = qsa('.B-answer-ct');
if (bct.length) {
  if (!want.length) { return res(false, '没有可填的答案字母', 0, 0, ''); }
  const scope = parseInt(p.scope, 10);
  const box = bct[(isNaN(scope) || scope < 1) ? 0 : (scope - 1)] || bct[0];
  const con = box.querySelector('.B-answerCon') || box;
  if (!qsa('span[data]', con).length) { return res(false, '共用选项里没有选项节点', 0, 0, ''); }
  // 只认 `data` 里的真字母：span 的文本是**打乱后**的显示字母，按文本匹配会点错项。
  const pickSpan = function () {
    return qsa('span[data]', con).filter(function (sp) { return !!SEL.test(cls(sp)); });
  };
  await waitJq();
  let clicked = 0;
  for (const w of want) {
    const nw = norm(w);
    const hit = qsa('span[data]', con).filter(function (sp) {
      return norm(sp.getAttribute('data')) === nw;
    })[0];
    if (!hit || SEL.test(cls(hit))) { continue; }
    fireTap(hit);
    await sleep(140);
    if (!SEL.test(cls(hit))) {
      // 页面 handler 没吃到事件：照它的语义直接改，再让它自己算隐藏域。
      qsa('span[data]', con).forEach(function (x) { x.classList.remove('check_answer'); });
      hit.classList.add('check_answer');
      try { if (typeof setBType === 'function') { setBType(); } } catch (e) {}
    }
    if (SEL.test(cls(hit))) { clicked++; }
  }
  try { if (typeof changeAnswered === 'function') { changeAnswered(); } } catch (e) {}
  const chosen = pickSpan().map(function (sp) { return norm(sp.getAttribute('data')); });
  const ok = want.every(function (w) { return chosen.indexOf(norm(w)) >= 0; });
  return res(ok,
    ok ? ('已选 ' + chosen.join(',')) : ('点击后选中「' + (chosen.join(',') || '无') + '」，目标 ' + want.join(',')),
    clicked, 0, chosen.join(''));
}

// ② 阅读理解 / 共用题干：每个 ul.answerList 是一小问，选项 li 里 em[data] 才是真字母。
const lists = qsa('ul.answerList');
if (lists.length) {
  if (!want.length) { return res(false, '没有可填的答案字母', 0, 0, ''); }
  const scope = parseInt(p.scope, 10);
  const ul = lists[(isNaN(scope) || scope < 1) ? 0 : (scope - 1)] || lists[0];
  const items = qsa('li', ul).filter(function (li) { return !!li.querySelector('em[data]'); });
  if (!items.length) { return res(false, '阅读理解里没有选项节点', 0, 0, ''); }
  // em 的文本是显示字母（打乱的），`data` 才是真字母；按文本匹配会点错项。
  const fresh = function () {
    return qsa('li', ul).filter(function (li) { return !!li.querySelector('em[data]'); });
  };
  await waitJq();
  let clicked = 0;
  for (const w of want) {
    const nw = norm(w);
    const hit = fresh().filter(function (li) {
      return norm(li.querySelector('em[data]').getAttribute('data')) === nw;
    })[0];
    if (!hit || SEL.test(cls(hit))) { continue; }
    // 单选是「加 cur 并清兄弟」，多选是逐个加 cur：都靠 li 自己处理。
    try { hit.click(); } catch (e) {}
    await sleep(140);
    const again = fresh().filter(function (li) {
      return norm(li.querySelector('em[data]').getAttribute('data')) === nw;
    })[0];
    if (again && !SEL.test(cls(again))) {
      // handler 没生效：照它的语义直接改，再调页面自己的收集函数。
      fresh().forEach(function (x) { x.classList.remove('cur'); });
      again.classList.add('cur');
      try { if (typeof process_01 === 'function') { process_01(again); } } catch (e) {}
    }
    clicked++;
  }
  try { if (typeof changeAnswered === 'function') { changeAnswered(); } } catch (e) {}
  const chosen = fresh().filter(function (li) { return SEL.test(cls(li)); })
    .map(function (li) { return norm(li.querySelector('em[data]').getAttribute('data')); });
  const ok = want.every(function (w) { return chosen.indexOf(norm(w)) >= 0; });
  return res(ok,
    ok ? ('已选 ' + chosen.join(',')) : ('点击后选中「' + (chosen.join(',') || '无') + '」，目标 ' + want.join(',')),
    clicked, 0, chosen.join(''));
}

// ③ 单选 / 多选 / 判断：div.Answer 一行一个选项。
const rows = qsa('div.Answer').filter(function (r) {
  return !!(r.querySelector('.choose') || r.querySelector('.dxcheck') || r.querySelector('.check'));
});
if (rows.length) {
  if (!want.length) { return res(false, '没有可填的答案字母', 0, 0, ''); }
  const spOf = function (r) {
    return r.querySelector('.choose') || r.querySelector('.dxcheck') || r.querySelector('.check');
  };
  const isSel = makeSel(rows.map(spOf));
  const target = function (w) {
    const nw = norm(w);
    for (const r of rows) {
      const sp = spOf(r);
      const letter = norm(sp.getAttribute('orichoice')) || norm(text(sp));
      if (letter !== '' && letter === nw) { return sp; }
      if (norm(text(r)) === nw) { return sp; }
      if (!isJudge) { continue; }
      const kind = pick(w);
      const data = String(sp.getAttribute('data') || '').toLowerCase();
      const t = norm(text(r));
      if (kind === 'yes' && (data === 'true' || t.indexOf('对') >= 0 || t.indexOf('正确') >= 0)) { return sp; }
      if (kind === 'no' && (data === 'false' || t.indexOf('错') >= 0)) { return sp; }
    }
    return null;
  };
  // 换页后页面脚本可能还没绑上点击 handler，先等它（最多 1.2 秒）。
  await waitJq();
  let clicked = 0;
  for (const w of want) {
    const sp = target(w);
    if (!sp || isSel(sp)) { continue; }
    if (await clickIt(sp)) { clicked++; }
  }
  // 还是没选上 = 空点（真机第 6、11 题）。照页面语义手动落一次，
  // 顺手把隐藏域写上——否则页面判「没作答」，「下一题」会卡住整卷。
  const all = rows.map(spOf);
  for (const w of want) {
    const sp = target(w);
    if (!sp || isSel(sp)) { continue; }
    if (hardSelect(sp, all, multi)) { clicked++; }
  }
  const hits = want.map(target).filter(function (x) { return !!x; });
  const ok = multi
    ? (hits.length === want.length && hits.every(isSel))
    : hits.some(isSel);
  const chosen = rows.filter(function (r) { return isSel(spOf(r)); })
    .map(function (r) { return norm(spOf(r).getAttribute('orichoice')) || norm(text(spOf(r))); });
  const stored = readStore();
  return res(ok,
    ok ? ('已选 ' + (chosen.join(',') || want.join(',')))
       : ('点击后选中「' + (chosen.join(',') || '无') + '」，目标 ' + want.join(',') + '，隐藏域「' + stored + '」'),
    clicked, 0, stored);
}

// ④ 填空 / 简答 / 名词解释：只有 UEditor，没有可点的选项。
//
// 抓下来的页面里，编辑器是 Ext 组件 `ananas.InnerEditor`：
//  - 简答：`var editor = Ext.create('ananas.InnerEditor', {renderTo:'ananas-editor-answer'})`
//    页面顶层 var ⇒ `window.editor`；内容落 `input#answerEditor`；
//  - 填空：`var editors = new Array()` + `editors[data-editorindex]`，每空一个；
//    内容落 `input#answer<questionId><itemId>`（真机页面上 id 就是
//    `answer4059482221`，即 qid + itemId）。
// 所以先按这两个全局变量写，再退回 `UE.instants`。**隐藏域也一起写**：
// 重新加载时页面正是从隐藏域回填编辑器（`$('#answer'+qid+itemId).val()` →
// `ueditor.setContent(c)`），写进去就等于把「已作答」钉住了。
if (p.type === 'blank' || p.essay === true) {
  const joined = blanks.join('\n');
  if (joined === '') { return res(false, '没有可写的内容', 0, 0, ''); }
  const ueOf = function (obj) {
    if (!obj) { return null; }
    if (typeof obj.setContent === 'function') { return obj; }
    if (obj.ueditor && typeof obj.ueditor.setContent === 'function') { return obj.ueditor; }
    return null;
  };
  const instants = function () {
    const out = [];
    const box = (window.UE && window.UE.instants) ? window.UE.instants : null;
    if (box) {
      for (const k in box) {
        if (Object.prototype.hasOwnProperty.call(box, k)) {
          const ed = ueOf(box[k]);
          if (ed && out.indexOf(ed) < 0) { out.push(ed); }
        }
      }
    }
    return out;
  };
  const setStore = function (id, v) {
    const el = id ? document.getElementById(id) : null;
    if (!el) { return false; }
    el.value = v;
    return true;
  };
  const typeInto = function (ed, v) {
    if (!ed) { return false; }
    ed.setContent(v);
    if (ed.sync) { ed.sync(); }
    return true;
  };
  let filled = 0;
  // 只有「一空一个编辑器」的填空题才有 .editorBlank；简答、名词解释、以及
  // 「一段话两个空」的填空题都是单个编辑器（页面用同一个 ananas-editor-answer
  // 模板，`var editor` 在顶层 ⇒ window.editor）。
  const blocks = (p.essay === true) ? [] : qsa('.Briefanswer.editorBlank');
  if (blocks.length) {
    const pool = instants();
    blocks.forEach(function (b, n) {
      let v = blanks[n] != null ? blanks[n] : '';
      if (v === '' && n === 0) { v = joined; }
      if (v === '') { return; }
      const idx = parseInt(b.getAttribute('data-editorindex'), 10);
      const inner = (!isNaN(idx) && window.editors && window.editors[idx])
        ? window.editors[idx] : null;
      const ed = ueOf(inner) || pool[n] || null;
      if (!typeInto(ed, v)) {
        const area = b.querySelector('[contenteditable="true"], textarea');
        if (area) {
          area.innerHTML = v;
          area.dispatchEvent(new Event('input', { bubbles: true }));
        }
      }
      const itemId = b.getAttribute('data-itemid');
      if (qid && itemId) { setStore('answer' + qid + itemId, v); }
      filled++;
    });
  } else {
    const pool = [ueOf(window.editor), ueOf(window.editors && window.editors[0])]
      .concat(instants());
    for (const ed of pool) {
      if (ed && typeInto(ed, joined)) { filled = 1; break; }
    }
    if (filled === 0) {
      const area = qsa('.Briefanswer [contenteditable="true"], .Briefanswer textarea')[0];
      if (area) {
        area.innerHTML = joined;
        area.dispatchEvent(new Event('input', { bubbles: true }));
        filled = 1;
      }
    }
    // 隐藏域才是提交时真正读的值（页面提交读 editor.getContent() 再写它，
    // 刷新时又从它回填编辑器），所以写成功也算这一题填上了。
    if (setStore('answerEditor', joined)) { filled = Math.max(filled, 1); }
  }

  const stored = readStore();
  return res(filled > 0,
    filled > 0 ? ('写入 ' + filled + ' 处') : '没找到可写入的编辑器或输入框',
    0, filled, stored);
}

return res(false, '这一页既没有选项也没有输入框', 0, 0, '');
''';
