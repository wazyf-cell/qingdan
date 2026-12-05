# -*- coding: utf-8 -*-
"""生成题库测试用的配图（纯 PIL 绘制，无外部素材）。

运行：python make_images.py
输出：out/img/*.png
"""

import os
from PIL import Image, ImageDraw, ImageFont, ImageChops

W, H = 900, 620
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out", "img")
FONT_CANDIDATES = [
    r"C:\Windows\Fonts\msyh.ttc",
    r"C:\Windows\Fonts\simhei.ttf",
    r"C:\Windows\Fonts\arial.ttf",
]


def font(size):
    for path in FONT_CANDIDATES:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except OSError:
                continue
    return ImageFont.load_default()


def canvas():
    img = Image.new("RGB", (W, H), "white")
    return img, ImageDraw.Draw(img)


def right_triangle():
    img, d = canvas()
    f, fs = font(34), font(30)
    A, C, B = (250, 150), (250, 490), (650, 490)
    d.line([A, C, B, A, C], fill="black", width=4)
    d.line([(250, 462), (278, 462), (278, 490)], fill="black", width=3)
    d.text((215, 110), "A", font=f, fill="black")
    d.text((212, 500), "C", font=f, fill="black")
    d.text((662, 500), "B", font=f, fill="black")
    d.text((196, 300), "6", font=fs, fill="black")
    d.text((440, 500), "8", font=fs, fill="black")
    d.text((430, 285), "?", font=fs, fill="black")
    img.save(os.path.join(OUT, "fig1_right_triangle.png"))


def bar_chart():
    img, d = canvas()
    f, fs = font(30), font(26)
    x0, y0, x1, y1 = 140, 500, 800, 120
    d.line([(x0, y1 - 20), (x0, y0), (x1 + 20, y0)], fill="black", width=3)
    values = [60, 70, 80, 90, 100]
    names = ["甲", "乙", "丙", "丁", "戊"]
    scale = (y0 - y1) / 110.0
    for v in (20, 40, 60, 80, 100):
        y = y0 - v * scale
        d.line([(x0, y), (x1, y)], fill=(210, 210, 210), width=1)
        d.text((90, y - 14), str(v), font=fs, fill="black")
    bw = 90
    for i, (v, name) in enumerate(zip(values, names)):
        left = x0 + 30 + i * 130
        top = y0 - v * scale
        d.rectangle([left, top, left + bw, y0], fill=(120, 160, 220), outline="black", width=2)
        d.text((left + 30, y0 + 12), name, font=fs, fill="black")
    d.text((60, y1 - 40), "成绩", font=fs, fill="black")
    img.save(os.path.join(OUT, "fig2_bar.png"))


def circuit():
    img, d = canvas()
    f, fs = font(30), font(28)
    top, bot, left, right = 180, 470, 170, 730
    d.line([(left, top), (right, top)], fill="black", width=4)
    d.line([(right, top), (right, bot)], fill="black", width=4)
    d.line([(left, top), (left, bot)], fill="black", width=4)
    d.line([(left, bot), (right, bot)], fill="black", width=4)
    # 电源（左下，电池符号）
    d.rectangle([left - 12, 300, left + 12, 350], fill="white", outline="black", width=4)
    d.line([(left, 300), (left, 350)], fill="white", width=6)
    d.line([(left - 26, 312), (left + 26, 312)], fill="black", width=4)
    d.line([(left - 14, 338), (left + 14, 338)], fill="black", width=4)
    # R1 / R2
    d.rectangle([300, top - 26, 420, top + 26], fill="white", outline="black", width=4)
    d.text((296, top - 74), "R1 = 2Ω", font=fs, fill="black")
    d.rectangle([520, top - 26, 640, top + 26], fill="white", outline="black", width=4)
    d.text((516, top - 74), "R2 = 4Ω", font=fs, fill="black")
    d.text((120, 380), "6V", font=f, fill="black")
    img.save(os.path.join(OUT, "fig3_circuit.png"))


def parabola():
    img, d = canvas()
    fs = font(24)
    ox, oy, unit = 300, 470, 90  # 原点位置与每单位像素

    def px(x):
        return int(ox + x * unit)

    def py(y):
        return int(oy - y * unit)

    for i in range(-2, 5):
        d.line([(px(i), py(-1.5)), (px(i), py(4.5))], fill=(225, 225, 225), width=1)
    for j in range(-1, 5):
        d.line([(px(-2), py(j)), (px(4), py(j))], fill=(225, 225, 225), width=1)
    d.line([(px(-2), py(0)), (px(4.5), py(0))], fill="black", width=3)
    d.line([(px(0), py(-1.5)), (px(0), py(4.8))], fill="black", width=3)
    pts = []
    x = -1.2
    while x <= 3.4:
        y = x * x - 2 * x
        pts.append((px(x), py(y)))
        x += 0.01
    d.line(pts, fill=(200, 40, 40), width=4)
    d.text((px(0) - 24, py(0) + 8), "O", font=fs, fill="black")
    d.text((px(4.5) - 6, py(0) + 8), "x", font=fs, fill="black")
    d.text((px(0) + 10, py(4.8)), "y", font=fs, fill="black")
    for i in (1, 2, 3):
        d.text((px(i) - 6, py(0) + 8), str(i), font=fs, fill="black")
    d.text((px(0) - 26, py(-1) - 8), "-1", font=fs, fill="black")
    img.save(os.path.join(OUT, "fig4_parabola.png"))


def ethanol():
    img, d = canvas()
    f = font(96)
    d.text((110, 240), "CH3 — CH2 — OH", font=f, fill="black")
    d.text((110, 380), "（乙醇的结构式）", font=font(34), fill=(90, 90, 90))
    img.save(os.path.join(OUT, "fig5_ethanol.png"))


def venn():
    img, d = canvas()
    f = font(40)
    a = (240, 170, 560, 490)
    b = (400, 170, 720, 490)
    mask = Image.new("L", (W, H), 0)
    md = ImageDraw.Draw(mask)
    md.ellipse(a, fill=255)
    bm = Image.new("L", (W, H), 0)
    ImageDraw.Draw(bm).ellipse(b, fill=255)
    inter = ImageChops.multiply(mask, bm)
    img.paste(Image.new("RGB", (W, H), (205, 215, 235)), mask=inter)
    d = ImageDraw.Draw(img)
    d.ellipse(a, outline="black", width=4)
    d.ellipse(b, outline="black", width=4)
    d.text((250, 120), "A", font=f, fill="black")
    d.text((680, 120), "B", font=f, fill="black")
    img.save(os.path.join(OUT, "fig6_venn.png"))


def main():
    os.makedirs(OUT, exist_ok=True)
    for fn in (right_triangle, bar_chart, circuit, parabola, ethanol, venn):
        fn()
        print("ok", fn.__name__)


if __name__ == "__main__":
    main()
