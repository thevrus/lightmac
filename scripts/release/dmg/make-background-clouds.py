#!/usr/bin/env python3
"""DMG window background: the site hero's sky and clouds at DMG size.

Mirrors website/src/components/Hero.astro + home.css (.sky, .clouds):
the sky gradient (the hero's stops, deepened, compressed to the 400pt
window) and the real cloud banks (website/public/sky/left.webp,
right.webp) hung at the bottom corners, stronger than the hero's 0.5
opacity, fading out toward the bottom.
Behind each icon sits a frosted-glass panel (the sky and clouds blurred
under a white tint, with a soft shadow and a light edge); the only other
drawing over it is the same thin arrow as make-background.swift.
Writes background.png (1x) and background@2x.png next to this file
(the names make-dmg.sh packs). Run: python3 scripts/release/dmg/make-background-clouds.py
Window size and icon centres must match make-dmg.sh, as in make-background.swift.
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
SKY = REPO / "website" / "public" / "sky"

WIDTH, HEIGHT = 660.0, 400.0
APP_CENTRE_X, APPS_CENTRE_X, ICON_CENTRE_Y = 170.0, 490.0, 183.0  # pt, from top-left
ARROW_WIDTH, HEAD_LENGTH = 5.0, 17.0
HEAD_ANGLE = math.radians(40.0)
CLOUD_OPACITY = 0.92  # hero ships 0.5 (home.css); here the banks are turned up so they read at DMG size
# The panel holds the icon and its label as one group. An app icon's art is 104 of its 128 pt, so
# the panel starts 26 pt outside the art on the sides and top; Finder's label ends about 92 pt
# below the icon centre, so the bottom edge sits at 112 to clear it.
# Finder's selection highlight (about 12 pt corners) sits 6 pt inside the panel, so 18 pt keeps the
# two corners concentric; a rounder panel lets the highlight poke through its corners.
PANEL_WIDTH, PANEL_RADIUS = 156.0, 18.0  # pt
PANEL_TOP, PANEL_BOTTOM = 78.0, 112.0  # pt above and below the icon centre

# .sky stops, compressed from the hero's rem scale to this window and deepened
# (the hero's stops at full strength, so the blue band actually reads).
SKY_STOPS = [
    (0.00, (255, 255, 255)),
    (0.08, (232, 243, 254)),
    (0.25, (207, 230, 252)),
    (0.50, (183, 219, 250)),
    (0.68, (169, 210, 248)),
    (0.82, (200, 228, 252)),
    (0.93, (238, 246, 254)),
    (1.00, (255, 255, 255)),
]


def lerp(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def sky_image(w, h):
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        t = y / max(h - 1, 1)
        for i in range(len(SKY_STOPS) - 1):
            t0, c0 = SKY_STOPS[i]
            t1, c1 = SKY_STOPS[i + 1]
            if t0 <= t <= t1:
                colour = lerp(c0, c1, (t - t0) / (t1 - t0) if t1 > t0 else 0)
                break
        for x in range(w):
            px[x, y] = colour
    return img.convert("RGBA")


def _mul(a, b):
    # Fade applied in paste_bank: full to 72% of the height, gone by 97%
    # (the hero mask goes 60% to 94%; the variant keeps more of the bank).
    from PIL import ImageChops
    return ImageChops.multiply(a, b)


def paste_bank(base, path, width_pt, side):
    scale = base.width / WIDTH
    width_px = round(width_pt * scale)
    cloud = Image.open(path).convert("RGBA")
    height_px = round(cloud.height * width_px / cloud.width)
    cloud = cloud.resize((width_px, height_px), Image.LANCZOS)
    # Hero opacity, then the shared bottom fade, applied in canvas space.
    a = cloud.getchannel("A").point(lambda v: round(v * CLOUD_OPACITY))
    x = 0 if side == "left" else base.width - width_px
    y = base.height - height_px
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    layer.alpha_composite(_with_alpha(cloud, a), (x, y))
    fa = layer.getchannel("A")
    fade = Image.new("L", (1, base.height))
    for row in range(base.height):
        t = row / max(base.height - 1, 1)
        fade.putpixel((0, row), 255 if t <= 0.72 else max(0, round(255 * (0.97 - t) / 0.25)))
    layer.putalpha(_mul(fa, fade.resize(base.size)))
    base.alpha_composite(layer)


def _with_alpha(img, a):
    img = img.copy()
    img.putalpha(a)
    return img


def rounded_mask(size, box, radius, outline=0):
    """An antialiased rounded rectangle (ImageDraw's own edges are jagged): filled, or only its
    outline when a width is given. The box is inclusive, as in ImageDraw."""
    k = 4
    big = Image.new("L", (size[0] * k, size[1] * k), 0)
    x0, y0, x1, y1 = box
    ImageDraw.Draw(big).rounded_rectangle(
        [x0 * k, y0 * k, (x1 + 1) * k - 1, (y1 + 1) * k - 1], radius=radius * k,
        fill=None if outline else 255, outline=255 if outline else None, width=outline * k)
    return big.resize(size, Image.BOX)


def glass_panels(img):
    """Frosted panels behind the two icons: the backdrop blurred and
    desaturated under a white tint (stronger at the top), a soft shadow
    cast below, and a light edge. Crops come from the pre-panel image so
    a shadow never bleeds into the frost."""
    scale = img.width / WIDTH
    size_x = round(PANEL_WIDTH * scale)
    size_y = round((PANEL_TOP + PANEL_BOTTOM) * scale)
    radius = round(PANEL_RADIUS * scale)
    pad = round(32 * scale)
    base = img.copy()
    for cx_pt in (APP_CENTRE_X, APPS_CENTRE_X):
        cx, cy = round(cx_pt * scale), round(ICON_CENTRE_Y * scale)
        x0, y0 = cx - size_x // 2, cy - round(PANEL_TOP * scale)
        box = [x0, y0, x0 + size_x - 1, y0 + size_y - 1]
        # Shadow: tight, low, blue-grey; one light direction (from above).
        shadow = Image.new("RGBA", img.size, (0, 0, 0, 0))
        off = round(6 * scale)
        ImageDraw.Draw(shadow).rounded_rectangle(
            [x0, y0 + off, x0 + size_x - 1, y0 + off + size_y - 1],
            radius=radius, fill=(32, 54, 84, 18))
        img.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(round(14 * scale))))
        # Frost: blur the backdrop crop, pull its colour back, tint with white.
        crop = base.crop((x0 - pad, y0 - pad, x0 + size_x + pad, y0 + size_y + pad))
        crop = crop.filter(ImageFilter.GaussianBlur(round(12 * scale)))
        crop = ImageEnhance.Color(crop.convert("RGB")).enhance(0.85).convert("RGBA")
        tint = Image.new("RGBA", crop.size, (0, 0, 0, 0))
        td = ImageDraw.Draw(tint)
        for y in range(crop.height):
            t = min(1.0, max(0.0, (y - pad) / max(size_y - 1, 1)))
            td.line([(0, y), (crop.width, y)], fill=(255, 255, 255, round(20 - 10 * t)))
        crop.alpha_composite(tint)
        mask = rounded_mask(
            crop.size, [pad, pad, pad + size_x - 1, pad + size_y - 1], radius)
        img.paste(crop, (x0 - pad, y0 - pad), mask)
        # Edge: one white line, brighter than the tint so the panel reads on cloud.
        edge = rounded_mask(img.size, box, radius, outline=max(1, round(1.0 * scale)))
        img.paste((255, 255, 255, 255), (0, 0), edge)


def draw_arrow(img):
    scale = img.width / WIDTH
    d = ImageDraw.Draw(img)
    y = ICON_CENTRE_Y * scale
    x0 = (APP_CENTRE_X + 104) * scale
    tip_x = (APPS_CENTRE_X - 104) * scale
    head_x = tip_x - HEAD_LENGTH * scale * math.cos(HEAD_ANGLE)
    dy = HEAD_LENGTH * scale * math.sin(HEAD_ANGLE)
    colour = (10, 10, 11, 255)  # #0a0a0b, as in make-background.swift
    width = max(1, round(ARROW_WIDTH * scale))
    d.line([(x0, y), (tip_x, y)], fill=colour, width=width)
    d.line([(head_x, y - dy), (tip_x, y)], fill=colour, width=width)
    d.line([(head_x, y + dy), (tip_x, y)], fill=colour, width=width)
    r = width / 2
    for cx, cy in [(x0, y), (tip_x, y), (head_x, y - dy), (head_x, y + dy)]:
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=colour)


def render(scale):
    w, h = round(WIDTH * scale), round(HEIGHT * scale)
    img = sky_image(w, h)
    paste_bank(img, SKY / "left.webp", 330, "left")
    paste_bank(img, SKY / "right.webp", 340, "right")
    glass_panels(img)
    draw_arrow(img)
    return img


if __name__ == "__main__":
    for scale, name in [(1.0, "background.png"), (2.0, "background@2x.png")]:
        out = HERE / name
        render(scale).convert("RGB").save(out)
        print(out)
