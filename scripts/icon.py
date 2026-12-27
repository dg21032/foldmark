"""Draws the Foldmark app icon: a folded sheet of paper with one highlighter stroke, on ink blue.

Usage: python3 scripts/icon.py [output.png]
Needs Pillow only. Draws at 4x and downsamples so edges are smooth. Output is an opaque 1024x1024 PNG.
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
SCALE = 4
N = SIZE * SCALE

INK = (31, 58, 95)          # 1F3A5F, the AccentColor light value
INK_DEEP = (22, 42, 70)     # shadow under the sheet
PAPER = (246, 240, 225)     # cream
PAPER_SHADE = (226, 215, 190)
PAPER_LINE = (196, 184, 156)
HIGHLIGHT = (246, 215, 74)  # F6D74A, the Highlighter light value


def s(v):
    return int(round(v * SCALE))


def rect(draw, x0, y0, x1, y1, r, fill):
    draw.rounded_rectangle([s(x0), s(y0), s(x1), s(y1)], radius=s(r), fill=fill)


def main(out: Path) -> None:
    img = Image.new("RGB", (N, N), INK)
    draw = ImageDraw.Draw(img)

    # Sheet bounds, in 1024-pixel coordinates.
    left, top, right, bottom = 190, 214, 834, 812
    fold = 512

    # Soft shadow under the sheet.
    shadow = Image.new("L", (N, N), 0)
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle([s(left), s(top + 16), s(right), s(bottom + 16)], radius=s(30), fill=170)
    shadow = shadow.filter(ImageFilter.GaussianBlur(s(14)))
    img.paste(INK_DEEP, (0, 0), shadow)
    draw = ImageDraw.Draw(img)

    # The sheet itself.
    rect(draw, left, top, right, bottom, 30, PAPER)

    # The fold: a soft crease shadow either side of the centre line, and a thin crease line.
    crease = Image.new("L", (N, N), 0)
    cd = ImageDraw.Draw(crease)
    cd.rectangle([s(fold - 4), s(top + 20), s(fold + 4), s(bottom - 20)], fill=150)
    crease = crease.filter(ImageFilter.GaussianBlur(s(16)))
    img.paste(PAPER_SHADE, (0, 0), crease)
    draw = ImageDraw.Draw(img)
    draw.rectangle([s(fold - 1.5), s(top + 4), s(fold + 1.5), s(bottom - 4)], fill=PAPER_LINE)

    # Faint ruled lines so each side reads as a written page.
    for y in (352, 404, 456):
        draw.rounded_rectangle([s(262), s(y), s(440), s(y + 14)], radius=s(7), fill=PAPER_LINE)
    for y in (300, 560, 612):
        draw.rounded_rectangle([s(580), s(y), s(760), s(y + 14)], radius=s(7), fill=PAPER_LINE)

    # One highlighter stroke across the right-hand page, slightly tilted.
    stroke = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    sk = ImageDraw.Draw(stroke)
    x0, x1, yc, half = 586, 762, 468, 27
    # Tilt by a few degrees around the stroke's centre.
    import math
    angle = math.radians(-5)
    cx, cy = (x0 + x1) / 2, yc
    pts = []
    for x, y in ((x0, yc - half), (x1, yc - half), (x1, yc + half), (x0, yc + half)):
        dx, dy = x - cx, y - cy
        pts.append((s(cx + dx * math.cos(angle) - dy * math.sin(angle)),
                    s(cy + dx * math.sin(angle) + dy * math.cos(angle))))
    sk.polygon(pts, fill=HIGHLIGHT + (255,))
    for cap_x in (x0, x1):
        dx, dy = cap_x - cx, 0
        px = cx + dx * math.cos(angle)
        py = cy + dx * math.sin(angle)
        r = s(half)
        sk.ellipse([s(px) - r, s(py) - r, s(px) + r, s(py) + r], fill=HIGHLIGHT + (255,))
    img.paste(stroke, (0, 0), stroke)

    out_img = img.resize((SIZE, SIZE), Image.LANCZOS).convert("RGB")
    out.parent.mkdir(parents=True, exist_ok=True)
    out_img.save(out, "PNG", optimize=True)
    print(f"wrote {out} ({SIZE}x{SIZE})")


if __name__ == "__main__":
    root = Path(__file__).resolve().parent.parent
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
    main(target)
