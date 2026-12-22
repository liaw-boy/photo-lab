#!/usr/bin/env python3
"""Draws the app icon: assets/icon_1024.png and assets/PhotoLab.icns (needs Pillow, and macOS for iconutil).

A photo with the app's white border and camera footer, on the ink of the interface. 16 and 32 px get a simpler
drawing (one bold footer line, no second line or dot) because thin details turn to mud there.
"""
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ASSETS = Path(__file__).resolve().parent.parent / "assets"
UNIT = 1024                      # the drawing is laid out on 1024 units; macOS wants an 824 body inside it
SCALE = 2                        # drawn larger, then reduced, for smooth edges
INK, PAPER, AMBER = (14, 14, 16), (252, 251, 248), (255, 168, 38)


def gradient(size, stops):
    """Vertical gradient; stops: [(position 0-1, rgb), ...]."""
    strip = Image.new("RGB", (1, size[1]))
    for y in range(size[1]):
        t = y / max(1, size[1] - 1)
        for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
            if t <= p1:
                k = (t - p0) / (p1 - p0)
                strip.putpixel((0, y), tuple(round(a + (b - a) * k) for a, b in zip(c0, c1)))
                break
    return strip.resize(size)


def draw(small=False):
    n = UNIT * SCALE

    def box(x0, y0, x1, y1):
        return [round(v * SCALE) for v in (x0, y0, x1, y1)]

    def mask(rect, radius):
        m = Image.new("L", (n, n), 0)
        ImageDraw.Draw(m).rounded_rectangle(box(*rect), radius * SCALE, fill=255)
        return m

    out = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    body = mask((100, 100, 924, 924), 186)
    out.paste(gradient((n, n), [(0, (58, 58, 63)), (1, INK)]), (0, 0), body)

    card = (252, 182, 772, 842) if not small else (222, 162, 802, 862)
    shadow = mask((card[0], card[1] + 18, card[2], card[3] + 18), 30).filter(ImageFilter.GaussianBlur(22 * SCALE))
    shadow = ImageChops.multiply(shadow.point(lambda v: v * 6 // 10), body)
    out.paste((0, 0, 0, 255), (0, 0, n, n), shadow)
    out.paste(PAPER, (0, 0, n, n), mask(card, 30))

    edge = 38 if not small else 52
    photo = (card[0] + edge, card[1] + edge, card[2] - edge, card[3] - (164 if not small else 190))
    w, h = photo[2] - photo[0], photo[3] - photo[1]
    scene = Image.new("RGB", (n, n))
    scene.paste(gradient((w * SCALE, h * SCALE), [(0, (52, 62, 112)), (0.5, (226, 110, 92)), (1, (255, 196, 112))]),
                (photo[0] * SCALE, photo[1] * SCALE))
    d = ImageDraw.Draw(scene)

    def at(x, y):
        return ((photo[0] + x * w) * SCALE, (photo[1] + y * h) * SCALE)

    r = 0.13 * w * SCALE
    cx, cy = at(0.68, 0.34)
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 238, 200))
    d.polygon([at(0.38, 1), at(0.76, 0.56), at(1.2, 1)], fill=(74, 52, 92))
    d.polygon([at(-0.2, 1), at(0.33, 0.42), at(0.86, 1)], fill=(30, 30, 58))
    out.paste(scene, (0, 0), mask(photo, 10))

    d = ImageDraw.Draw(out)
    x, y = photo[0], photo[3]
    if small:
        d.rounded_rectangle(box(x, y + 62, x + 300, y + 128), 33 * SCALE, fill=INK)
    else:
        d.rounded_rectangle(box(x, y + 44, x + 236, y + 74), 15 * SCALE, fill=INK)
        d.rounded_rectangle(box(x, y + 98, x + 330, y + 118), 10 * SCALE, fill=(168, 166, 162))
        d.ellipse(box(photo[2] - 44, y + 44, photo[2], y + 88), fill=AMBER)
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
