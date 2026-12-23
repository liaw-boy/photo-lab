#!/usr/bin/env python3
"""Draws the app icon: assets/icon_1024.png and assets/PhotoLab.icns (needs Pillow, and macOS for iconutil).

A photo with the app's white border and camera footer on a flat green, without gradients or shadows. 16 and 32 px get
a simpler drawing (larger photo, one hill, a bold footer line, no dot) because thin details turn to mud there.
"""
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw

ASSETS = Path(__file__).resolve().parent.parent / "assets"
UNIT = 1024                      # the drawing is laid out on 1024 units; macOS wants an 824 body inside it
SCALE = 4                        # drawn larger, then reduced, for smooth edges
GREEN, PAPER, SKY, SUN = (92, 131, 116), (255, 255, 255), (242, 192, 120), (255, 244, 220)
SLATE, SAGE, CLAY = (51, 80, 90), (111, 143, 138), (217, 115, 78)


def draw(small=False):
    out = Image.new("RGBA", (UNIT * SCALE, UNIT * SCALE), (0, 0, 0, 0))
    d = ImageDraw.Draw(out)

    def rect(x0, y0, x1, y1, fill, radius=0):       # PIL paints the last pixel too, hence - 1
        d.rounded_rectangle([x0 * SCALE, y0 * SCALE, x1 * SCALE - 1, y1 * SCALE - 1], radius * SCALE, fill=fill)

    def circle(x, y, r, fill):
        rect(x - r, y - r, x + r, y + r, fill, r)

    def shape(fill, *points):
        d.polygon([(x * SCALE, y * SCALE) for x, y in points], fill=fill)

    rect(100, 100, 924, 924, GREEN, 186)
    if small:
        rect(224, 160, 800, 864, PAPER, 30)
        rect(288, 224, 736, 672, SKY)
        circle(616, 344, 72, SUN)
        shape(SLATE, (288, 672), (288, 560), (448, 400), (720, 672))
        rect(288, 736, 608, 800, SLATE, 32)
    else:
        rect(272, 196, 752, 828, PAPER, 30)
        rect(314, 238, 710, 678, SKY)
        circle(592, 352, 56, SUN)
        shape(SLATE, (314, 678), (314, 560), (452, 408), (640, 678))
        shape(SAGE, (536, 678), (632, 536), (710, 632), (710, 678))
        rect(314, 736, 544, 766, SLATE, 15)
        circle(688, 751, 24, CLAY)
    return out


def main():
    full, simple = draw(), draw(small=True)
    full.resize((UNIT, UNIT), Image.LANCZOS).save(ASSETS / "icon_1024.png", optimize=True)
    with tempfile.TemporaryDirectory() as tmp:
        iconset = Path(tmp) / "PhotoLab.iconset"
        iconset.mkdir()
        for pt in (16, 32, 128, 256, 512):
            for k, suffix in ((1, ""), (2, "@2x")):
                px = pt * k
                (simple if px <= 32 else full).resize((px, px), Image.LANCZOS).save(
                    iconset / f"icon_{pt}x{pt}{suffix}.png")
        subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(ASSETS / "PhotoLab.icns")], check=True)


if __name__ == "__main__":
    main()
