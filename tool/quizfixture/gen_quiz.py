# -*- coding: utf-8 -*-
"""把 questions_data.py 渲染成超星「推荐格式」的 docx + txt。

运行：python gen_quiz.py
输出：out/清单测试题库-50题.docx / .txt
"""

import os
import sys

from docx import Document
from docx.shared import Cm

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import questions_data as qd  # noqa: E402

BASE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(BASE, "out")
IMG = os.path.join(OUT, "img")
LETTERS = "ABCDEFGH"


def question_lines(n, q):
    """普通题 -> 文本行；复合题 -> raw 拆行。"""
    if "raw" in q:
        lines = q["raw"].strip("\n").split("\n")
        lines[0] = f"{n}." + lines[0]
        return lines, None
    lines = [f"{n}.【{q['t']}】{q['s']}"]
    for i, opt in enumerate(q.get("o") or []):
        lines.append(f"{LETTERS[i]}.{opt}")
    lines.append(f"答案：{q['a']}")
    if q.get("d"):
        lines.append(f"难易程度：{q['d']}")
    if q.get("n"):
        lines.append(f"答案解析：{q['n']}")
    return lines, q.get("img")


def build_docx(path, questions):
    doc = Document()
    for n, q in enumerate(questions, start=1):
        lines, img = question_lines(n, q)
        for i, line in enumerate(lines):
            doc.add_paragraph(line)
            if i == 0 and img:
                doc.add_picture(os.path.join(IMG, img), width=Cm(8))
        doc.add_paragraph("")
    doc.save(path)


def build_txt(path, questions):
    out = []
    for n, q in enumerate(questions, start=1):
        lines, img = question_lines(n, q)
        if img:
            lines.insert(1, f"（配图见 img/{img}，导入后在题目编辑器里插入）")
        out.extend(lines)
        out.append("")
    with open(path, "w", encoding="utf-8") as fh:
        fh.write("\n".join(out))


def main():
    os.makedirs(OUT, exist_ok=True)
    qs = qd.QUESTIONS
    docx_path = os.path.join(OUT, "清单测试题库-50题.docx")
    txt_path = os.path.join(OUT, "清单测试题库-50题.txt")
    build_docx(docx_path, qs)
    build_txt(txt_path, qs)
    n_img = sum(1 for q in qs if q.get("img"))
    n_raw = sum(1 for q in qs if "raw" in q)
    print(f"题目 {len(qs)} 道（复合题 {n_raw} 组，图片题 {n_img} 道）")
    print("docx:", docx_path)
    print("txt :", txt_path)


if __name__ == "__main__":
    main()
