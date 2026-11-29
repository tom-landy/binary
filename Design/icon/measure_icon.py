"""Measure an app icon's mark against the Warhound icon spec.

Usage: python3 measure_icon.py icon.png            (a square PNG, ideally the 1024x1024 master)
       python3 measure_icon.py --watch watch.png    (Watch icons: checks the circular crop instead of the span)
Needs Pillow and NumPy. Finds the mark by how far each pixel stands out from the dark background
(colour or brightness), so faint shapes and low-saturation accents such as silver are measured too.
"""
import sys
from collections import Counter

import numpy as np
from PIL import Image

TARGET_SPAN, TARGET_STROKE, WATCH_REACH = 0.74, 0.10, 0.43


def runs(line):
    out, start = [], None
    for i, on in enumerate(line):
        if on and start is None:
            start = i
        elif not on and start is not None:
            out.append(i - start)
            start = None
    if start is not None:
        out.append(len(line) - start)
    return out


def measure(path):
    img = np.asarray(Image.open(path).convert('RGB')).astype(float) / 255
    size = img.shape[1]
    # Background: the darker tones in the corner regions, i.e. the icon's base colour. Using the darker
    # tenth means a screenshot with light rounded-corner surroundings is still read correctly.
    corners = np.concatenate([img[:size // 6, :size // 6].reshape(-1, 3), img[-size // 6:, -size // 6:].reshape(-1, 3)])
    base = corners[np.argsort(corners.max(-1))[len(corners) // 10]]
    # A pixel is part of the mark when it is clearly lighter than the base or clearly coloured.
    lift = img.max(-1) - base.max()
    chroma = img.max(-1) - img.min(-1)
    mark = (lift > 0.16) | ((chroma > 0.22) & (lift > 0.08))
    # Near-white grey pixels are screenshot surroundings outside the icon's rounded corners, not the mark.
    mark &= ~((img.min(-1) > 0.85) & (chroma < 0.08))
    ys, xs = np.where(mark)
    if len(xs) == 0:
        sys.exit('No mark found: is this an icon on a dark background?')
    span = max(xs.max() - xs.min(), ys.max() - ys.min()) / size
    centre = ((xs.max() + xs.min()) / 2 / size - 0.5, (ys.max() + ys.min()) / 2 / size - 0.5)
    # Stroke: the most common width of the mark across rows and columns. Arcs dominate, dots are rarer.
    widths = [w for row in mark for w in runs(row)] + [w for col in mark.T for w in runs(col)]
    widths = [w for w in widths if w > size * 0.02]
    stroke = Counter(round(w / (size * 0.005)) for w in widths).most_common(1)[0][0] * 0.005
    reach = np.hypot(xs - size / 2, ys - size / 2).max() / size
    return span, stroke, centre, reach


if __name__ == '__main__':
    watch = sys.argv[1] == '--watch'
    span, stroke, (cx, cy), reach = measure(sys.argv[-1])
    ok = lambda value, target, tol: 'OK' if abs(value - target) <= tol else 'ADJUST'
    if watch:
        print(f'reach       {reach:.1%}  target at most {WATCH_REACH:.0%} from centre   '
              f'{"OK" if reach <= WATCH_REACH + 0.005 else "ADJUST"}')
    else:
        print(f'mark span   {span:.0%}   target {TARGET_SPAN:.0%} ±2%   {ok(span, TARGET_SPAN, 0.02)}')
    print(f'stroke      {stroke:.1%}  target {TARGET_STROKE:.0%} ±1%  {ok(stroke, TARGET_STROKE, 0.01)}')
    print(f'off-centre  x {cx:+.1%}, y {cy:+.1%}   target within ±1.5%   '
          f'{"OK" if max(abs(cx), abs(cy)) <= 0.015 else "ADJUST"}')
