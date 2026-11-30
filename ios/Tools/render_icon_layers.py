#!/usr/bin/env python3
"""Draws the vector layer of Kesta's app icon (ios/Kesta/Kesta/Resources/AppIcon.icon/Assets).

The mark is a heart made of interval bars: five rounded bars, the two inner ones tallest (the
heart's lobes), the centre one starting at the cleft and running down to the point, the outer
ones short (the heart's sides). One warm gradient, coral to orange, runs across them.

Writes one SVG on a 1024-point canvas; Icon Composer adds the glass, depth and appearances.

Usage: python3 -I ios/Tools/render_icon_layers.py
"""
from pathlib import Path

CANVAS = 1024
WIDTH = 86            # bar width; the ends are fully round
PITCH = 138           # centre to centre
# (top, bottom) of each bar, left to right, before centring.
BARS = [(302, 556), (226, 700), (300, 822), (226, 700), (302, 556)]


def svg():
    top = min(t for t, _ in BARS)
    bottom = max(b for _, b in BARS)
    shift = CANVAS / 2 - (top + bottom) / 2        # centre the heart vertically
    first = CANVAS / 2 - PITCH * (len(BARS) - 1) / 2
    rects = []
    for i, (t, b) in enumerate(BARS):
        x = first + PITCH * i - WIDTH / 2
        rects.append(f'  <rect x="{x:.1f}" y="{t + shift:.1f}" width="{WIDTH}" height="{b - t}" rx="{WIDTH / 2}"/>')
    body = "\n".join(rects)
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {CANVAS} {CANVAS}" width="{CANVAS}" height="{CANVAS}">\n'
            '<defs>\n'
            '  <linearGradient id="warm" gradientUnits="userSpaceOnUse" x1="220" y1="200" x2="800" y2="830">\n'
            '    <stop offset="0" stop-color="#F2506F"/>\n'
            '    <stop offset="0.55" stop-color="#FF5A5F"/>\n'
            '    <stop offset="1" stop-color="#FF8049"/>\n'
            '  </linearGradient>\n'
            '</defs>\n'
            f'<g fill="url(#warm)">\n{body}\n</g>\n</svg>\n')


out = Path(__file__).resolve().parent.parent / "Kesta" / "Kesta" / "Resources" / "AppIcon.icon" / "Assets"
out.mkdir(parents=True, exist_ok=True)
for old in out.glob("*.svg"):
    old.unlink()
(out / "heart.svg").write_text(svg())
print(f"Wrote {out / 'heart.svg'}")
