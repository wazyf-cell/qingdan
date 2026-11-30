#!/usr/bin/env python3
"""M7.2 题库夹具：按 answererWrapper 标准契约返回答案。

只用于本地验收（127.0.0.1），不连任何真实题库：

    python tool/fixture/bank_server.py 18081
    adb reverse tcp:18081 tcp:18081

契约：POST /search  {"question": "...", "options": "...", "type": "..."}
      -> {"code":0,"message":"success","data":[{"question","answer","explanation"}]}

夹具里故意留两题不收录（图片题 105、复合小题 106a），用来验证
「题库未命中 → AI 兜底」这条分支。答案格式照学习通：选择题给字母，
多选题字母连写，填空题多空用 # 分隔。
"""

import json
import re
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

BANK = [
    ("太阳系中体积最大的行星是", "A", "木星体积最大"),
    ("下列哪些数是质数", "AC", "2 和 7 是质数，4 不是"),
    ("标准大气压下，纯水的沸点是 100°C", "对", "标准大气压下水沸点 100°C"),
    ("《静夜思》的作者是____，朝代是____", "李白#唐朝", "李白，唐代"),
    ("阅读材料，回答下面两小题。（2）一年中哪一天北半球白昼最长", "B", "夏至"),
]

PUNCT = re.compile(r"[\s,.;:?!\"'()\[\]{}<>/\\|`~@#$%^&*_+=\-—…·，。？！；：、“”‘’（）【】《》]")


def norm(text: str) -> str:
    return PUNCT.sub("", text or "").lower()


def bigrams(text: str) -> set:
    if len(text) < 2:
        return {text}
    return {text[i:i + 2] for i in range(len(text) - 1)}


def dice(a: str, b: str) -> float:
    if not a or not b:
        return 0.0
    if a == b:
        return 1.0
    x, y = bigrams(a), bigrams(b)
    return 2 * len(x & y) / (len(x) + len(y))


def read_body(handler) -> bytes:
    """读请求体：优先 Content-Length，其次 chunked。

    Dart 的 HttpClient 在没显式设 contentLength 时会用 chunked 发送，
    只读 Content-Length 的实现会拿到空 body —— 客户端那边看起来就像
    「题库一条都没命中」，排查成本极高。夹具两种都支持。
    """
    if "chunked" in (handler.headers.get("Transfer-Encoding") or "").lower():
        out = b""
        while True:
            line = handler.rfile.readline().strip()
            if not line:
                continue
            size = int(line.split(b";")[0], 16)
            if size == 0:
                handler.rfile.readline()
                break
            out += handler.rfile.read(size)
            handler.rfile.read(2)
        return out
    length = int(handler.headers.get("Content-Length") or 0)
    return handler.rfile.read(length) if length else b""


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):  # noqa: N802
        raw = read_body(self)
        text = ""
        for enc in ("utf-8", "gbk"):
            try:
                text = raw.decode(enc)
                break
            except UnicodeDecodeError:
                continue
        try:
            payload = json.loads(text or "{}")
        except json.JSONDecodeError:
            payload = {}
        question = norm(str(payload.get("question", "")))
        hits = [
            {"question": q, "answer": a, "explanation": e}
            for (q, a, e) in BANK
            if dice(question, norm(q)) >= 0.55
        ]
        body = json.dumps(
            {"code": 0, "message": "success", "data": hits},
            ensure_ascii=False,
        ).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        print(f"[bank] {question[:30]} -> {len(hits)} hit", flush=True)

    def log_message(self, fmt, *args):  # 静音默认访问日志
        pass


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 18081
    print(f"bank fixture on http://127.0.0.1:{port}/search", flush=True)
    HTTPServer(("127.0.0.1", port), Handler).serve_forever()
