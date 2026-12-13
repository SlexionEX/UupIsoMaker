#!/usr/bin/env python3
# ---------------------------------------------------------------------------
# 生成 Linux 桌面包用的方形应用图标 packaging/uupisomaker.png。
#
#   python packaging/make-icon.py
#
# 只依赖 Pillow。图标是深色底 + 霓虹光盘环 + "ISO" 字样，
# 与应用界面的赛博朋克配色一致（主色 #00d9ff）。
# ---------------------------------------------------------------------------
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

S = 1024                      # 先按 4 倍画，再缩到 256，边缘更干净
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "uupisomaker.png")

BG_TOP = (13, 17, 23)
BG_BOTTOM = (18, 26, 38)
CYAN = (0, 217, 255)
TEXT = (230, 237, 243)


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def vertical_gradient(w, h, top, bottom):
    img = Image.new("RGB", (1, h))
    px = img.load()
    for y in range(h):
        px[0, y] = lerp(top, bottom, y / max(1, h - 1))
    return img.resize((w, h))


def rounded_mask(size, radius):
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size - 1, size - 1], radius=radius, fill=255)
    return mask


def build():
    img = vertical_gradient(S, S, BG_TOP, BG_BOTTOM).convert("RGBA")
    mask = rounded_mask(S, int(S * 0.22))
    img.putalpha(mask)

    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    g = ImageDraw.Draw(glow)
    cx = cy = S // 2
    r_out = int(S * 0.34)
    g.ellipse([cx - r_out, cy - r_out, cx + r_out, cy + r_out],
              outline=CYAN + (255,), width=int(S * 0.045))
    g.ellipse([cx - r_out + int(S * 0.085), cy - r_out + int(S * 0.085),
               cx + r_out - int(S * 0.085), cy + r_out - int(S * 0.085)],
              outline=CYAN + (120,), width=int(S * 0.012))
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.022))
    img = Image.alpha_composite(img, glow)

    d = ImageDraw.Draw(img)

    # 光盘中心孔
    r_hole = int(S * 0.075)
    d.ellipse([cx - r_hole, cy - r_hole, cx + r_hole, cy + r_hole], fill=(10, 13, 18, 255))

    # ISO 字样
    font_path = None
    for cand in (r"C:\Windows\Fonts\arialbd.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"):
        if os.path.exists(cand):
            font_path = cand
            break
    if font_path is None:
        raise SystemExit("找不到粗体字体，无法绘制 ISO 字样")
    font = ImageFont.truetype(font_path, int(S * 0.155))
    text = "ISO"
    box = d.textbbox((0, 0), text, font=font)
    tw, th = box[2] - box[0], box[3] - box[1]
    d.text((cx - tw / 2 - box[0], cy + int(S * 0.155) - th / 2 - box[1]), text, font=font, fill=TEXT)

    # 右下角一道霓虹弧，暗示"正在生成"
    arc_box = [cx - r_out, cy - r_out, cx + r_out, cy + r_out]
    d.arc(arc_box, start=-60, end=40, fill=CYAN + (255,), width=int(S * 0.045))

    out = img.resize((256, 256), Image.LANCZOS)
    out.save(OUT, "PNG", optimize=True)
    print("wrote", OUT, out.size)


if __name__ == "__main__":
    build()
