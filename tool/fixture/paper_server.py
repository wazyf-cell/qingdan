"""多页隔离试卷夹具：模拟学习通手机版「一页一题 + index 直达」。

为什么要它：整卷预取（`chaoxing_answer_prefetch_bridge.dart`）靠
`/work/phone/doHomeWork?...&index=N` 逐页 loadUrl 读完整卷。真实账号没有练习作业时，
只能在本地夹具上验这条路——夹具把「一页一题 + hidden 导航域 + 答题卡 N/总数」照原样复刻。

启动（端口 18080 与应用内「答题调试」默认一致）：

    python tool/fixture/paper_server.py
    adb reverse tcp:18080 tcp:18080
    设置 → 答题调试 → http://127.0.0.1:18080/m71_fixture.html

页面结构见同目录 `paper_page.py`（一页一题的 HTML 与题目数据都在那儿）。
答案存在服务端内存（`/state` 可查、`/reset` 清空），刷新页面仍在——用来验「回填后重载保持」。

整卷（`.questionLi`）与「待重做」态走另一条路：

    http://127.0.0.1:18080/full.html            # 整卷，正常可作答
    http://127.0.0.1:18080/full.html?redo=1     # 整卷，页头「未达到及格线，请重做」

`/full.html` 就是同目录 `m71_fixture.html`（不放在 `/work/phone/` 下，路由才会判成整卷）。
`?redo=1` 时点选项只闪高亮、不选中、不写隐藏域，与真机表现一致；页内「重做」按钮
**不重载页面**就地解锁，用来压「点完重做、页面没重新加载，答题页还能不能再开跑」。
"""

import json
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

from paper_page import DEFAULT_SLOW_MS, QUESTIONS, page_html, scaled

PORT = 18080

_HERE = os.path.dirname(os.path.abspath(__file__))

# 整卷页（`.questionLi` 结构）不在这里现渲染，直接用 m71_fixture.html：
# 它的 DOM 与真机桌面整卷一致，且 `?redo=1` 能进「待重做」态。放在
# `/full.html`（不含 `/work/phone/`）是为了让路由判定成「整卷」而不是单题页。
STATIC_FILES = {
    "/full.html": ("m71_fixture.html", "text/html; charset=utf-8"),
    "/one.png": ("one.png", "image/png"),
}

ANSWERS = {}  # qid -> "A" / "A,C" / "true" / "作者\n朝代"

# 运行时旋钮（压未验的两个变量用，见待做清单 §7.9）：
#   GET /count?n=49     整卷改成 n 题（压「49 页整卷」的读放大）
#   GET /slow?ms=12000  「下一题」到换页的延迟（压 kAdvanceTimeout 8 秒超时）
STATE = {"questions": list(QUESTIONS), "slow": DEFAULT_SLOW_MS}


class Handler(BaseHTTPRequestHandler):
    def _send(self, code, body, ctype="text/html; charset=utf-8"):
        raw = body.encode("utf-8") if isinstance(body, str) else body
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def _redirect(self, target):
        self.send_response(302)
        self.send_header("Location", target)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def _nav(self, q):
        return {
            "courseId": (q.get("courseId") or ["251764121"])[0],
            "classId": (q.get("classId") or ["119468703"])[0],
            "workRelationId": (q.get("workRelationId") or ["59047151"])[0],
            "workRelationAnswerId": (q.get("workRelationAnswerId") or ["55727797"])[0],
            "knowledgeid": (q.get("knowledgeid") or ["0"])[0],
            "enc": (q.get("enc") or ["fixtureenc"])[0],
            "source": (q.get("source") or ["0"])[0],
        }

    def do_GET(self):
        u = urlparse(self.path)
        static = STATIC_FILES.get(u.path)
        if static is not None:
            name, ctype = static
            with open(os.path.join(_HERE, name), "rb") as f:
                self._send(200, f.read(), ctype)
            return
        if u.path == "/m71_fixture.html":
            # 应用内「答题调试」默认地址就是这条；302 到真实形状的路径，
            # 因为 `isSinglePageUrl()` 只认 URL 里含 `/work/phone/doHomeWork`。
            self._redirect("/mooc-ans/work/phone/doHomeWork" + (
                ("?" + u.query) if u.query else "?index=0"))
            return
        if u.path in ("/", "/mooc-ans/work/phone/doHomeWork"):
            q = parse_qs(u.query)
            try:
                index = int((q.get("index") or ["0"])[0])
            except ValueError:
                index = 0
            questions = STATE["questions"]
            index = max(0, min(len(questions) - 1, index))
            self._send(200, page_html(index, self._nav(q), ANSWERS,
                                      questions, STATE["slow"]))
            return
        if u.path == "/count":
            q = parse_qs(u.query)
            n = int((q.get("n") or [str(len(QUESTIONS))])[0])
            STATE["questions"] = scaled(n)
            ANSWERS.clear()
            self._send(200, "questions=%d" % n, "text/plain; charset=utf-8")
            return
        if u.path == "/slow":
            q = parse_qs(u.query)
            STATE["slow"] = int((q.get("ms") or [str(DEFAULT_SLOW_MS)])[0])
            self._send(200, "slow=%d" % STATE["slow"], "text/plain; charset=utf-8")
            return
        if u.path == "/state":
            self._send(200, json.dumps(ANSWERS, ensure_ascii=False),
                       "application/json")
            return
        if u.path == "/reset":
            ANSWERS.clear()
            self._send(200, "cleared", "text/plain; charset=utf-8")
            return
        self._send(404, "not found", "text/plain; charset=utf-8")

    def do_POST(self):
        u = urlparse(self.path)
        n = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(n).decode("utf-8") if n else ""
        form = parse_qs(raw)
        if u.path == "/mooc-ans/work/phone/doNormalHomeWorkSubmit":
            qid = (form.get("qid") or [""])[0]
            ans = (form.get("answer") or [""])[0]
            if qid:
                ANSWERS[qid] = ans
            self._send(200, json.dumps(
                {"status": True, "qid": qid, "answer": ans}, ensure_ascii=False),
                "application/json")
            return
        self._send(404, "not found", "text/plain; charset=utf-8")

    def log_message(self, fmt, *args):
        sys.stderr.write("[paper] %s\n" % (fmt % args))


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else PORT
    print("paper fixture on http://127.0.0.1:%d/m71_fixture.html" % port)
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
