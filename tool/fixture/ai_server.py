#!/usr/bin/env python3
"""假的 OpenAI 兼容模型服务：只为在真机上压「批量作答 10 题一次」这条链路。

真实网关（3425）会 429/500，也没法按剧本作答，所以验收用这个替身：

    python tool/fixture/ai_server.py 3426
    adb reverse tcp:3426 tcp:3426
    设置 → AI 答题 → 接口地址 http://127.0.0.1:3426/v1，模型填 fake-model，Key 留空

三个剧本（`GET /mode?m=` 切，`GET /stats` 看请求数，`GET /reset` 清计数）：

  ok       每道题都答，用来验「纯 AI 模式整卷作答」
  partial  批量请求只答前一半、剩下干脆不写——验「漏题逐题降级」是否真的兜住，
           而不是整卷记失败
  garbage  一律回一句人话，不成 JSON——验解析失败时如实记失败、不伪造答案

注意：这是夹具，答案按题干关键词硬编码，**不是模型**。
"""

import json
import re
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PORT = 3426

MODE = {"m": "ok"}
# 每个请求先睡多久（毫秒）。验「求解中途停止 / 单题超时」时把它调大，
# 否则夹具 0 延迟，点「停止」和答完之间没有可操作的窗口。
SLOW = {"ms": 0}
STATS = {"chat": 0, "batch": 0, "single": 0, "batch_items": 0, "screen_qa": 0}

# 题干关键词 -> (answer, confidence)。数组 = 多选 / 多空。
ANSWERS = [
    ("太阳系", "A", 1.0),
    ("质数", ["A", "C"], 1.0),
    ("偶数", ["A", "C"], 1.0),
    ("沸点", "对", 0.95),
    ("静夜思", ["李白", "唐朝"], 0.95),
    ("HTTP", "B", 0.9),
    # 复合题两小问（m71_fixture 的第 6 题）：题干里没有题型词，靠这两条命中，
    # 用来验「小题按客观题建模后能真的填进去」。
    ("升起", "A", 0.95),
    ("白昼最长", "B", 0.95),
]

BLOCK = re.compile(r"【(\d+)】(.*?)(?=【\d+】|\Z)", re.S)


def answer_for(block):
    """按题干关键词给答案；认不出就按题型给个低置信度的默认值。"""
    for key, ans, conf in ANSWERS:
        if key in block:
            return ans, conf
    if "多选题" in block:
        return ["A"], 0.5
    if "判断题" in block:
        return "对", 0.5
    if "填空题" in block:
        return ["答案"], 0.4
    return "A", 0.5


def item(n, block):
    ans, conf = answer_for(block)
    return {"n": n, "answer": ans, "confidence": conf, "explanation": "夹具按关键词作答"}


def batch_content(user_text):
    blocks = BLOCK.findall(user_text)
    total = len(blocks)
    if MODE["m"] == "garbage":
        return "好的，我看了一下这些题，答案大概是这样。"
    keep = total if MODE["m"] == "ok" else max(1, total // 2)
    STATS["batch_items"] += keep
    return json.dumps([item(int(n), b) for n, b in blocks[:keep]],
                      ensure_ascii=False)


def single_content(user_text):
    if MODE["m"] == "garbage":
        return "这道题我选 A 吧。"
    return json.dumps(item(1, user_text), ensure_ascii=False)


def screen_qa_content(user_text):
    """截屏搜题（整屏截图 → 一句话答案）的夹具回复。

    真模型会先认题再作答；夹具不认图，只按发送者是不是截屏搜题来区分，
    回一句写在卡片上很像回事的答案，用来验「截图→请求→卡片」这条管子通没通。
    """
    if MODE["m"] == "garbage":
        return "好的，这张截图里有一道题，答案是 A。"
    return "答案：A 木星\n理由：太阳系里体积最大的行星是木星，质量也是最大的（夹具回复）。"


class Handler(BaseHTTPRequestHandler):
    def _send(self, code, body, ctype="application/json; charset=utf-8"):
        raw = body.encode("utf-8") if isinstance(body, str) else body
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self):
        u = urlparse(self.path)
        if u.path == "/v1/models":
            self._send(200, json.dumps(
                {"object": "list", "data": [{"id": "fake-model", "object": "model"}]}))
            return
        if u.path == "/mode":
            MODE["m"] = (parse_qs(u.query).get("m") or ["ok"])[0]
            self._send(200, MODE["m"], "text/plain; charset=utf-8")
            return
        if u.path == "/slow":
            SLOW["ms"] = int((parse_qs(u.query).get("ms") or ["0"])[0])
            self._send(200, "slow=%d" % SLOW["ms"], "text/plain; charset=utf-8")
            return
        if u.path == "/stats":
            self._send(200, json.dumps(STATS, ensure_ascii=False))
            return
        if u.path == "/reset":
            for k in STATS:
                STATS[k] = 0
            self._send(200, "reset", "text/plain; charset=utf-8")
            return
        self._send(404, json.dumps({"error": "not found"}))

    def do_POST(self):
        u = urlparse(self.path)
        n = int(self.headers.get("Content-Length") or 0)
        try:
            raw = self.rfile.read(n).decode("utf-8") if n else "{}"
        except UnicodeDecodeError:
            self._send(400, json.dumps({"error": "body is not utf-8"}))
            return
        if u.path != "/v1/chat/completions":
            self._send(404, json.dumps({"error": "not found"}))
            return
        try:
            body = json.loads(raw)
        except ValueError:
            self._send(400, json.dumps({"error": "bad json"}))
            return
        if not isinstance(body, dict):
            self._send(400, json.dumps({"error": "body must be an object"}))
            return
        msgs = body.get("messages") or []
        user = ""
        for m in msgs:
            if m.get("role") == "user":
                c = m.get("content")
                # 带图时 content 是数组，取 text 段；夹具不分图。
                user = c if isinstance(c, str) else " ".join(
                    p.get("text", "") for p in c if isinstance(p, dict))
        is_batch = "道题" in user and "【1】" in user
        is_screen_qa = "识别截图里的题目" in user
        STATS["chat"] += 1
        STATS["batch" if is_batch else "single"] += 1
        if is_screen_qa:
            STATS["screen_qa"] = STATS.get("screen_qa", 0) + 1
            content = screen_qa_content(user)
        else:
            content = batch_content(user) if is_batch else single_content(user)
        if SLOW["ms"] > 0:
            time.sleep(SLOW["ms"] / 1000.0)
        self._send(200, json.dumps({
            "id": "chatcmpl-fixture",
            "object": "chat.completion",
            "model": body.get("model") or "fake-model",
            "choices": [{
                "index": 0,
                "message": {"role": "assistant", "content": content},
                "finish_reason": "stop",
            }],
            "usage": {"prompt_tokens": 100, "completion_tokens": 20,
                      "total_tokens": 120},
        }, ensure_ascii=False))

    def log_message(self, fmt, *args):
        sys.stderr.write("[ai] %s %s\n" % (MODE["m"], fmt % args))


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else PORT
    print("fake ai on http://127.0.0.1:%d/v1 (model=fake-model)" % port)
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
