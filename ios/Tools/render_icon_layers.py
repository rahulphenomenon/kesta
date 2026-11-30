#!/usr/bin/env python3
"""Draws the vector layers of Kesta's app icon (ios/Kesta/Kesta/Resources/AppIcon.icon/Assets).

The mark is a heart made of an interval session: five work reps with four recoveries between.
Each bar runs up from the heart's lower edge. Work reps reach the heart's top edge, so their tops
draw the heart, with reps on both lobes; recoveries stop part-way, the way effort drops between reps.

Writes two SVG layers on a 1024-point canvas, one for the work reps and one for the easy bars,
so Icon Composer can give them different depth.

Usage: python3 ios/Tools/render_icon_layers.py
"""
import math
from pathlib import Path

CANVAS = 1024
BOX = (172, 214, 680, 620)   # heart box: x, y, width, height
GAP = 22                     # space between bars
EASY = {1: 0.42, 3: 0.42, 5: 0.42, 7: 0.42}         # recovery bar index: share of the height it fills
WIDTHS = [1, 0.7, 1, 0.7, 1, 0.7, 1, 0.7, 1]        # relative bar widths, first rep to last


def cubic(p0, p1, p2, p3, t):
    u = 1 - t
    return tuple(u**3 * a + 3 * u * u * t * b + 3 * u * t * t * c + t**3 * d for a, b, c, d in zip(p0, p1, p2, p3))


def outline():
    """The heart as a dense polygon in canvas points."""
    x0, y0, w, h = BOX
    def p(x, y): return (x0 + w * x, y0 + h * y)
    curves = [
        (p(0.5, 1), p(0.2, 0.78), p(0, 0.55), p(0, 0.3)),
        (p(0, 0.3), p(0, 0.02), p(0.38, -0.04), p(0.5, 0.16)),
        (p(0.5, 0.16), p(0.62, -0.04), p(1, 0.02), p(1, 0.3)),
        (p(1, 0.3), p(1, 0.55), p(0.8, 0.78), p(0.5, 1)),
    ]
    return [cubic(*c, i / 400) for c in curves for i in range(400)]


POLY = outline()


def span(x):
    """Top and bottom of the heart at x."""
    ys = []
    for (ax, ay), (bx, by) in zip(POLY, POLY[1:] + POLY[:1]):
        if (ax - x) * (bx - x) <= 0 and ax != bx:
            ys.append(ay + (by - ay) * (x - ax) / (bx - ax))
    return min(ys), max(ys)


def bars():
    x0, _, w, _ = BOX
    unit = (w - GAP * (len(WIDTHS) - 1)) / sum(WIDTHS)
    x = x0 + 2   # stay just inside the outline so every column has a top and a bottom
    for index, rel in enumerate(WIDTHS):
        width = unit * rel - (4 if index == len(WIDTHS) - 1 else 0)
        xs = [x + width * i / 24 for i in range(25)]
        fill = EASY.get(index)
        top, bottom = [], []
        for cx in xs:
            t, b = span(cx)
            top.append((cx, t if fill is None else b - (b - t) * fill))
            bottom.append((cx, b))
        yield index in EASY, top + bottom[::-1]
        x += unit * rel + GAP


def svg(polygons):
    paths = "\n".join(
        '  <path d="M' + " L".join(f"{px:.1f} {py:.1f}" for px, py in poly) + ' Z"/>' for poly in polygons)
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {CANVAS} {CANVAS}" '
            f'width="{CANVAS}" height="{CANVAS}">\n<g fill="#FF5A5F">\n{paths}\n</g>\n</svg>\n')


out = Path(__file__).resolve().parent.parent / "Kesta" / "Kesta" / "Resources" / "AppIcon.icon" / "Assets"
out.mkdir(parents=True, exist_ok=True)
all_bars = list(bars())
(out / "work.svg").write_text(svg([poly for easy, poly in all_bars if not easy]))
(out / "easy.svg").write_text(svg([poly for easy, poly in all_bars if easy]))
print(f"Wrote {out}")
