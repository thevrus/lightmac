#!/usr/bin/env python3
"""Build the 5120x2880 picture shown on the display in the hero render.

    python3 make_screen.py <app-window.png> <out.png> [--time "9:41"] [--grey-lights] [--no-window]

Also writes <out.png>.json with the window rectangle in screen pixels; with
--no-window the rectangle is still reported, only not drawn.

The app window capture is pasted at its own pixel size when that is 52-62% of
the screen width (so nothing is resampled), otherwise it is scaled to 57%.
Everything else (wallpaper, menu bar, shadow) is drawn here. Needs Pillow only.
"""
import argparse
import json
import math
import pathlib
import random

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

W, H = 5120, 2880
MENU_H = 48  # 24 pt at 2x
SF = "/System/Library/Fonts/SFNS.ttf"
FALLBACK = "/System/Library/Fonts/HelveticaNeue.ttc"


def font(size, weight):
    try:
        f = ImageFont.truetype(SF, size)
        try:
            f.set_variation_by_axes([weight] if len(f.get_variation_axes()) == 1 else
                                    [weight if a["name"] in (b"Weight", "Weight") else a["default"]
                                     for a in f.get_variation_axes()])
        except Exception:
            pass
        return f
    except Exception:
        return ImageFont.truetype(FALLBACK, size)


def smooth(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def wallpaper():
    """A Raycast-style flow: warm ribbons of red and orange crossing violet on near-black.
    Computed small, enlarged and blurred. Our own gradient, drawn in code, not Raycast's artwork."""
    sw, sh = 640, 360
    img = Image.new("RGB", (sw, sh))
    px = img.load()
    for j in range(sh):
        v = j / (sh - 1)
        for i in range(sw):
            u = i / (sw - 1)
            # slowly bending coordinates; the ribbons are level sets of these
            w = v + 0.22 * math.sin(2.0 * u + 0.4) + 0.05 * math.sin(5.0 * u + 2.2 * v + 1.0)
            w2 = v - 0.30 * math.sin(1.5 * u - 0.8) + 0.05 * math.sin(3.8 * u - 2.6 * v)
            w3 = v + 0.15 * math.sin(1.2 * u + 2.4) + 0.18 * u
            # near-black body, a touch warmer at the top
            r, g, b = 16 + 6 * (1 - v), 11 + 4 * (1 - v), 18 + 8 * v
            # deep red body of the warm flow
            k = math.exp(-((w - 0.52) / 0.34) ** 2)
            r += 105 * k; g += 18 * k; b += 22 * k
            # orange core riding the same flow, strongest upper-left
            k = math.exp(-((w - 0.44) / 0.20) ** 2) * (0.30 + 0.70 * (1 - smooth(0.15, 0.95, u)))
            r += 130 * k; g += 58 * k; b += 10 * k
            # violet crossing the other way, strongest lower-right
            k = math.exp(-((w2 - 0.58) / 0.26) ** 2) * (0.25 + 0.75 * smooth(0.2, 0.95, u))
            r += 62 * k; g += 16 * k; b += 92 * k
            # cool blue-violet pool low on the right
            k = math.exp(-((w3 - 0.80) / 0.24) ** 2) * smooth(0.35, 1.0, u)
            r += 14 * k; g += 30 * k; b += 78 * k
            # pale warm crest where the flows cross
            k = math.exp(-((w2 - 0.42) / 0.05) ** 2) * smooth(0.3, 0.9, u) * 0.35
            r += 90 * k; g += 62 * k; b += 34 * k
            # shadow side of the warm flow
            k = math.exp(-((w - 0.72) / 0.10) ** 2) * 0.5
            r *= 1 - k; g *= 1 - k; b *= 1 - k
            px[i, j] = (int(min(255, r)), int(min(255, g)), int(min(255, b)))
    img = img.filter(ImageFilter.GaussianBlur(3))
    img = img.resize((W, H), Image.BICUBIC).filter(ImageFilter.GaussianBlur(12))
    # fine noise so the gradients do not band after 8-bit quantisation
    noise = Image.effect_noise((W, H), 2.2).convert("RGB")
    img = ImageChops.add(img, noise, scale=1, offset=-128)
    return img


def menu_bar(img, clock):
    bar = Image.new("RGBA", (W, MENU_H), (0, 0, 0, 70))
    img.paste(bar, (0, 0), bar)
    d = ImageDraw.Draw(img)
    x = 40
    y = MENU_H // 2
    for i, word in enumerate(["LightMac", "File", "Edit", "View", "Window", "Help"]):
        f = font(27, 700 if i == 0 else 510)
        d.text((x, y), word, font=f, fill=(255, 255, 255), anchor="lm")
        x += d.textlength(word, font=f) + 40
    f = font(27, 510)
    d.text((W - 36, y), clock, font=f, fill=(255, 255, 255), anchor="rm")


def colour_lights(win):
    """The capture was taken unfocused (grey dots). A front window has colours."""
    s = 8
    box = (0, 0, 160, 60)
    layer = Image.new("RGBA", ((box[2]) * s, (box[3]) * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for cx, col in ((33, (255, 95, 87)), (73, (254, 188, 46)), (113, (40, 200, 64))):
        r = 12.6
        d.ellipse(((cx - r) * s, (27 - r) * s, (cx + r) * s, (27 + r) * s), fill=col + (255,))
    layer = layer.resize((box[2], box[3]), Image.LANCZOS)
    win.alpha_composite(layer, (0, 0))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("window")
    ap.add_argument("out")
    ap.add_argument("--time", default="Fri 18 Dec  9:41")
    ap.add_argument("--texture", help="also write a smaller copy for the 3D scene")
    ap.add_argument("--texture-width", type=int, default=2560)
    ap.add_argument("--no-window", action="store_true",
                    help="wallpaper and menu bar only (plate for an HTML window on top)")
    ap.add_argument("--grey-lights", action="store_true",
                    help="keep the window's traffic lights as captured")
    a = ap.parse_args()

    random.seed(7)
    img = wallpaper()

    win = Image.open(a.window).convert("RGBA")
    if not a.grey_lights:
        colour_lights(win)
    frac = win.width / W
    if not 0.52 <= frac <= 0.62:
        nw = round(W * 0.57)
        win = win.resize((nw, round(win.height * nw / win.width)), Image.LANCZOS)
    # a little transparent, so the wallpaper keeps showing through the window
    alpha = win.getchannel("A").point(lambda p: int(p * 0.9))
    win.putalpha(alpha)

    x = (W - win.width) // 2
    y = MENU_H + (H - MENU_H - win.height) // 2

    with open(a.out + ".json", "w") as f:
        json.dump({"screen": [W, H], "window": [x, y, win.width, win.height]}, f)
    if a.no_window:
        menu_bar(img, a.time)
        img.save(a.out)
        print("screen (no window):", a.out, img.size)
        return

    # window shadow: wide soft one plus a tight contact one, both from the alpha
    alpha = win.getchannel("A")
    for blur, dy, strength in ((70, 44, 0.55), (10, 6, 0.35)):
        pad = blur * 3
        sh = Image.new("L", (win.width + 2 * pad, win.height + 2 * pad), 0)
        sh.paste(alpha, (pad, pad))
        sh = sh.filter(ImageFilter.GaussianBlur(blur)).point(lambda p: int(p * strength))
        img.paste((0, 0, 0), (x - pad, y - pad + dy), sh)
    # hairline rim, as macOS draws around dark windows
    rim = alpha.filter(ImageFilter.MaxFilter(3))
    rim = ImageChops.subtract(rim, alpha).point(lambda p: int(p * 0.22))
    img.paste((255, 255, 255), (x, y), rim)
    img.paste(win, (x, y), win)

    menu_bar(img, a.time)
    img.save(a.out)
    if a.texture:
        # Half-size copy for the render. The display is about 1300 px wide in the
        # final picture; resampling here keeps thin dark text from washing out.
        img.resize((a.texture_width, a.texture_width * H // W), Image.LANCZOS).save(a.texture)
    print("screen:", a.out, img.size, "window at", (x, y), win.size)


if __name__ == "__main__":
    main()
