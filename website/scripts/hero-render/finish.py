#!/usr/bin/env python3
"""Turn the 16-bit render into the 8-bit hero PNG, and check its edges are #000.

    python3 finish.py <render.png> <out.png> [width]
    python3 finish.py --check <image> [<image> ...]
"""
import sys

from PIL import Image


def border_max(im, band=24):
    im = im.convert("RGB")
    w, h = im.size
    worst = 0
    for box in ((0, 0, w, band), (0, h - band, w, h), (0, 0, band, h), (w - band, 0, w, h)):
        worst = max(worst, max(hi for _, hi in im.crop(box).getextrema()))
    return worst


def check(paths):
    ok = True
    for p in paths:
        im = Image.open(p).convert("RGB")
        w, h = im.size
        corners = [im.getpixel(c) for c in ((0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1))]
        worst = border_max(im)
        lossy = p.endswith(".webp")
        good = all(c == (0, 0, 0) for c in corners) and worst <= (2 if lossy else 0)
        ok &= good
        print(f"{'PASS' if good else 'FAIL'} {p} {w}x{h} corners={corners} max in 24 px border={worst}")
    return ok


if __name__ == "__main__":
    if sys.argv[1] == "--check":
        sys.exit(0 if check(sys.argv[2:]) else 1)
    im = Image.open(sys.argv[1]).convert("RGB")
    width = int(sys.argv[3]) if len(sys.argv) > 3 else im.width
    if width != im.width:      # the scene is rendered at 2x and reduced here
        im = im.resize((width, round(im.height * width / im.width)), Image.LANCZOS)
    im.save(sys.argv[2], optimize=True)
    print("wrote", sys.argv[2], im.size)
