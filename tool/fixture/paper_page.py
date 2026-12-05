"""隔离试卷夹具的页面渲染：题目数据 + 一页一题的 HTML。

页面结构照抄手机单题页，不是桌面整卷页（2026-12-01 从 49 页真机留档核对）：

  - 题干 `div.ans-cc`，题型 `span.focusSpan[aria-label]`；
  - 题号 `input#questionId`、`input#index`（0 基）、总数 `ul.AnswerCard` 里的「N/M」；
  - 单选 `div.Answer > span.choose[orichoice]`，选中态 `checked`；
  - 多选 `div.Answer > span.dxcheck[orichoice]`，选中态 `dxchecked`；
  - 判断 `div.Answer > span.check[data=true|false]`，选中态 `checked`；
  - 填空「一空一个编辑器」：`div.Briefanswer.editorBlank[data-editorindex][data-itemid]`，
    每空的值落 `input#answer<qid><itemId>`（真机 id 形如 `answer4059482221`）；
  - 答案隐藏域 `input#answers<qid>`（`name="answer<qid>"`）。

桌面整卷那套 `.questionLi[data]` / `span.num_option[data]` 在这里**不能用**：
手机链路的提取与填写脚本只认上面的结构，混用会让每一题都判成「没识别到题目」。
"""

# (qid, 题型, 题干, kind, 选项/空)
QUESTIONS = [
    ("201", "单选题", "太阳系中体积最大的行星是？", "single",
     [("A", "木星"), ("B", "土星"), ("C", "地球")]),
    ("202", "多选题", "下列哪些数是质数？", "multi",
     [("A", "2"), ("B", "4"), ("C", "7")]),
    ("203", "判断题", "标准大气压下，纯水的沸点是 100°C。", "judge",
     [("true", "正确"), ("false", "错误")]),
    ("204", "填空题", "《静夜思》的作者是____，朝代是____。", "fill",
     [("1", "第一空"), ("2", "第二空")]),
    ("205", "单选题", "HTTP 协议默认端口是？", "single",
     [("A", "21"), ("B", "80"), ("C", "443")]),
    ("206", "多选题", "下列哪些是偶数？", "multi",
     [("A", "2"), ("B", "3"), ("C", "4")]),
]
TOTAL = len(QUESTIONS)

# 「下一题」跳转前的等待，单位毫秒。真机实测 0.6–1.5 秒；调大用来压
# `kAdvanceTimeout`（8 秒）那条超时分支——超时后应用必须报「无法前进」并停，
# 而不是无限轮询或默默把后面几题当成已填。
DEFAULT_SLOW_MS = 700


def scaled(n):
    """把 6 道模板题复制成 n 题，用来压「49 页整卷」的读放大。

    题干前缀题号、qid 换成不重复的号段，题型轮转——只为让每一页都和上一页不同，
    从而真的走满 n 次 loadUrl + 提取。
    """
    if n == len(QUESTIONS):
        return list(QUESTIONS)
    rows = []
    for i in range(n):
        qid, type_name, stem, kind, opts = QUESTIONS[i % len(QUESTIONS)]
        rows.append(("9%05d" % i, type_name, "第 %d 题：%s" % (i + 1, stem),
                     kind, opts))
    return rows

# 各题型的 span class 与选中态 class，与真机页一致。
SPAN_CLASS = {"single": "choose", "multi": "dxcheck", "judge": "check"}
ON_CLASS = {"single": "checked", "multi": "dxchecked", "judge": "checked"}


def esc(s):
    return (s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;"))


def question_html(qid, type_name, stem, kind, opts, stored):
    """一页一题的题目本体，结构对齐手机单题页。"""
    head = (
        '<span class="focusSpan" aria-label="%s"></span>'
        '<h3 class="mark_name"><span class="colorShallow">(%s)</span></h3>'
        '<div class="ans-cc">%s</div>'
        % (esc(type_name), esc(type_name), esc(stem)))

    if kind == "fill":
        # 真机的填空题是「一空一个编辑器」：`.Briefanswer.editorBlank` 带
        # `data-editorindex` 与 `data-itemid`，值落 `input#answer<qid><itemId>`。
        # 应用走的就是这条分支（fill_scripts ④ 的 blocks 路径），夹具必须复刻，
        # 否则会退到「整段写进 #answerEditor」的兜底分支，验不到真实链路。
        # 服务端存的是「按空换行拼接」的整段答案（真机提交也是这个形状）。
        parts = stored.split("\n") if stored else []
        areas = []
        hiddens = []
        for n, label in opts:
            i = int(n) - 1
            val = parts[i] if i < len(parts) else ""
            # data-itemid 只放空号；应用拼的是 'answer' + qid + itemId，
            # 真机 id 形如 answer4059482221（qid 后接空号）。
            item = "%s" % n
            areas.append(
                '<div class="Briefanswer editorBlank" data-editorindex="%d" data-itemid="%s">'
                '<textarea placeholder="%s">%s</textarea></div>'
                % (i, item, esc(label), esc(val)))
            hiddens.append(
                '<input type="hidden" id="answer%s%s" name="answer%s%s" value="%s">'
                % (qid, item, qid, item, esc(val)))
        body = (
            '%s<a class="saveQuestion" onclick="saveQuestion()">保存</a>'
            '<input type="hidden" id="answers%s" name="answer%s" value="%s">%s'
            % ("".join(areas), qid, qid, esc(stored), "".join(hiddens)))
    else:
        letters = [x for x in stored.split(",") if x]
        rows = []
        for letter, text in opts:
            cls = SPAN_CLASS[kind]
            on = ON_CLASS[kind] if letter in letters else ""
            if kind == "judge":
                mark = 'data="%s"' % letter
                disp = ""
            else:
                mark = 'orichoice="%s"' % letter
                disp = letter
            rows.append(
                '<div class="Answer" onclick="tapRow(this)">'
                '<span class="%s %s" %s>%s</span>'
                '<p class="centerSpan">%s</p></div>'
                % (cls, on, mark, esc(disp), esc(text)))
        body = (
            '<div class="stem_answer">%s</div>'
            '<input type="hidden" id="answers%s" name="answer%s" value="%s">'
            % ("".join(rows), qid, qid, esc(stored)))

    return '<div class="singleQuesId" id="sigleQuestionDiv_%s">%s%s</div>' % (
        qid, head, body)


def page_html(index, nav, answers, questions=None, slow_ms=DEFAULT_SLOW_MS):
    qs = questions or QUESTIONS
    total = len(qs)
    index = max(0, min(total - 1, index))
    qid, type_name, stem, kind, opts = qs[index]
    stored = answers.get(qid, "")
    body = question_html(qid, type_name, stem, kind, opts, stored)
    hidden = "".join(
        '<input type="hidden" id="%s" name="%s" value="%s">' % (k, k, esc(v))
        for k, v in nav.items())
    return """<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>整卷预取夹具 · %(no)d/%(total)d</title>
<style>
 body{font-family:sans-serif;margin:0;padding:12px 12px 110px;background:#f5f6f8;color:#222}
 h1{font-size:15px;margin:0 0 6px}
 .banner{background:#fff3cd;border:1px solid #ffe08a;padding:8px;border-radius:8px;font-size:12px;margin-bottom:10px}
 .singleQuesId{background:#fff;border-radius:8px;padding:10px}
 .ans-cc{font-size:14px;line-height:1.5;margin:6px 0 12px;font-weight:600}
 h3.mark_name{font-size:13px;margin:4px 0 2px;color:#888;font-weight:500}
 div.Answer{display:flex;gap:8px;align-items:flex-start;padding:10px;border:1px solid #d7dbe0;border-radius:8px;margin:8px 0;cursor:pointer}
 div.Answer .choose,div.Answer .dxcheck,div.Answer .check{min-width:22px;height:22px;line-height:22px;text-align:center;border:1px solid #c3c8cf;border-radius:50%%;font-weight:600;font-size:12px}
 div.Answer .choose.checked,div.Answer .check.checked{background:#3b6cf6;border-color:#3b6cf6;color:#fff}
 div.Answer .dxcheck.dxchecked{background:#3b6cf6;border-color:#3b6cf6;color:#fff}
 div.Answer .centerSpan{margin:0;font-size:14px;line-height:1.5}
 .Briefanswer textarea{width:100%%;min-height:44px;border:1px solid #d7dbe0;border-radius:8px;padding:6px;margin:4px 0;box-sizing:border-box}
 .saveQuestion{display:inline-block;margin-top:4px;color:#3b6cf6;border:1px solid #3b6cf6;border-radius:6px;padding:4px 10px;font-size:12px;cursor:pointer}
 ul.AnswerCard{list-style:none;padding:0;margin:10px 0;font-size:13px;color:#555}
 #server{font-size:12px;background:#e8f5e9;border:1px solid #b7dfb9;padding:8px;border-radius:8px;margin-bottom:10px;white-space:pre-wrap}
 .bar{position:fixed;left:0;right:0;bottom:0;background:#fff;border-top:1px solid #e0e0e0;padding:10px 12px;display:flex;gap:10px}
 .bar button{flex:1;padding:10px;font-size:14px;border-radius:8px;border:1px solid #999;background:#fff}
</style></head><body>
<h1>整卷预取夹具（本地，不是超星页面）</h1>
<div class="banner">一页一题，靠 URL 的 <b>index</b> 直达；点「下一题」先存再跳，与真实页同一顺序。</div>
%(hidden)s
<input type="hidden" id="index" value="%(index)d">
<input type="hidden" id="questionId" name="questionId" value="%(qid)s">
<ul class="AnswerCard"><li>%(no)d / %(total)d</li></ul>
<div id="server">服务端已存：%(storedlist)s</div>
%(body)s
<div class="bar">
  <button onclick="getTheNextQuestion(this, -1)">上一题</button>
  <button onclick="getTheNextQuestion(this, 1)">下一题</button>
</div>
<script>
var QID = '%(qid)s';
var IDX = %(index)d;
var TOTAL = %(total)d;
var SLOW = %(slow)d;  // 「下一题」到真正换页的延迟，/slow?ms= 可调
function goto(n){ var u = new URL(location.href); u.searchParams.set('index', n); location.href = u.href; }
// 真实页把「存当前题 + 跳下一页」做进同一个入口，应用就按
// getTheNextQuestion(this, ∓1) 的第二个参数区分上一题 / 下一题。
// 夹具必须还原这个签名，否则回填阶段找不到「下一题」。
// 跳转必须晚于「点按钮的 JS 求值返回」。真实页是先发保存请求、
// 等回调再换页，所以求值能正常回包；夹具若在同一拍里改 location，
// WebView 会销毁 JS 上下文，Dart 侧 await 的求值永远拿不到结果。
function getTheNextQuestion(el, step){
  saveCurrent(function(){
    var n = IDX + (step > 0 ? 1 : -1);
    if (n < 0) n = 0;
    if (n > TOTAL - 1) n = TOTAL - 1;
    setTimeout(function(){ goto(n); }, SLOW);
  });
}
function storeEl(qid){ return document.getElementById('answers' + qid); }
function currentValue(qid){
  var el = storeEl(qid);
  var v = el ? String(el.value || '') : '';
  if (v) { return v; }
  var ed = document.getElementById('answerEditor');
  return ed ? String(ed.value || '') : '';
}
// 点一行选项：单选 / 判断是互斥，多选是开关。选中态 class 必须与真机页一致，
// 因为填写脚本的「是否已选」就是按这四个 class 判的。
function tapRow(row){
  var sp = row.querySelector('.choose, .dxcheck, .check');
  if (!sp) { return; }
  var qid = QID;
  var multi = sp.classList.contains('dxcheck');
  var key = sp.getAttribute('orichoice') || sp.getAttribute('data') || '';
  var cur = currentValue(qid);
  var letters = cur ? cur.split(',') : [];
  var i = letters.indexOf(key);
  if (!multi) { letters = i >= 0 ? [] : [key]; }
  else if (i >= 0) { letters.splice(i, 1); } else { letters.push(key); }
  var all = row.parentNode.querySelectorAll('div.Answer');
  for (var k = 0; k < all.length; k++) {
    var s = all[k].querySelector('.choose, .dxcheck, .check');
    if (!s) { continue; }
    var kk = s.getAttribute('orichoice') || s.getAttribute('data') || '';
    var on = letters.indexOf(kk) >= 0;
    s.classList.toggle('checked', on && !s.classList.contains('dxcheck'));
    s.classList.toggle('dxchecked', on && s.classList.contains('dxcheck'));
  }
  saveValue(qid, letters.join(','));
}
// 读「当前这页填了什么」。真机的填空题值落在每空的隐藏域
// `#answer<qid><itemId>`（编辑器 sync 写进去的），文本框只是显示层；
// 应用也只写隐藏域，所以必须先读隐藏域，再退回文本框。
function blankValues(){
  var out = [];
  var blocks = document.querySelectorAll('.Briefanswer.editorBlank');
  for (var i = 0; i < blocks.length; i++) {
    var item = blocks[i].getAttribute('data-itemid');
    var el = document.getElementById('answer' + QID + item);
    var v = el ? String(el.value || '') : '';
    if (!v) {
      var t = blocks[i].querySelector('textarea');
      v = t ? String(t.value || '') : '';
    }
    out.push(v);
  }
  if (!out.length) {
    var areas = document.querySelectorAll('.Briefanswer textarea');
    for (var n = 0; n < areas.length; n++) { out.push(String(areas[n].value || '')); }
  }
  return out;
}
function saveQuestion(){
  saveValue(QID, blankValues().join('\\n'));
}
function saveValue(qid, value){
  var el = storeEl(qid);
  if (el) { el.value = value; }
  var ed = document.getElementById('answerEditor');
  if (ed && !el) { ed.value = value; }
  window.submitAjaxHandle = { aborted: false };
  var x = new XMLHttpRequest();
  x.open('POST', '/mooc-ans/work/phone/doNormalHomeWorkSubmit', true);
  x.setRequestHeader('Content-Type', 'application/x-www-form-urlencoded');
  x.onreadystatechange = function(){
    if (x.readyState === 4) { window.submitAjaxHandle = null; }
  };
  x.send('qid=' + encodeURIComponent(qid) + '&answer=' + encodeURIComponent(value));
}
// 存当前题。填空题的答案是被写进隐藏域的（真机上由 UEditor 的 sync 写），
// 而应用只写隐藏域、不写 textarea，所以这里**空文本框要退回隐藏域**，
// 否则「下一题」会用空串覆盖掉刚填的答案。
function saveCurrent(done){
  var qid = QID;
  var v = blankValues().join('\\n');
  if (!v) { v = currentValue(qid); }
  saveValue(qid, v);
  setTimeout(done, 120);
}
window.submitAjaxHandle = null;
</script></body></html>""" % dict(
        no=index + 1, total=total, index=index, qid=qid, body=body,
        slow=slow_ms,
        hidden=hidden,
        storedlist=" / ".join("%s:%s" % (q, v or "空") for q, v in answers.items())
        or "（空）")
