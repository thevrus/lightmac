"""Puts the app icon's layers together: the fur rendered by live.py, and the face as shapes over it.

    uv run --no-project --with pillow --with numpy design/mascot/icon.py <icon.png> scripts/release/AppIcon.icon [flat.png]

The fur is one opaque layer. The eyes, their points of light and the smile are plain shapes, so the system can recolour
them for the dark, clear and tinted icons. No shadow, gloss or rounded corner is drawn here: the system adds its own.
flat.png: the same picture in one layer, for places that take only that.
"""
import sys

import numpy as np
from PIL import Image, ImageDraw

SIDE = 1024
VIEW, MIDDLE = 1.36, 0.04  # the camera of live.py's icon
B = 2.17 / 76  # one box part, on a ball of radius 1
EYE_X, EYE_Z, EYE_R, EYE_HALF = 9 * B, 9 * B, 3.6 * B, 7.4 * B
MOUTH_Z, MOUTH_R, MOUTH_HALF, MOUTH_HANG = -5.2 * B, 1.25 * B, 8.6 * B, 9 * B

k = SIDE / VIEW


def at(x, z):
    return SIDE / 2 + x * k, SIDE / 2 - (z - MIDDLE) * k


def svg(name, body):
    with open(f"{out}/Assets/{name}.svg", "w") as f:
        f.write(f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIDE}" height="{SIDE}" '
                f'viewBox="0 0 {SIDE} {SIDE}">{body}</svg>\n')


fur, out = sys.argv[1], sys.argv[2]


def features(room):
    """White where the eyes and the smile are, `room` pixels wider all round."""
    mask = Image.new("L", (SIDE, SIDE))
    pen = ImageDraw.Draw(mask)
    for side in (-1, 1):
        x, y = at(side * EYE_X, EYE_Z)
        r, half = EYE_R * k + room, EYE_HALF * k + room
        pen.rounded_rectangle([x - r, y - half, x + r, y + half], r, 255)
    for v in np.linspace(-1, 1, 97):
        pen.circle(at(MOUTH_HALF * v, MOUTH_Z - MOUTH_HANG / 2 * (1 - v * v)), MOUTH_R * k + room, 255)
    return mask


def soft(a, reach):
    bell = np.exp(-0.5 * (np.arange(-3 * reach, 3 * reach + 1) / reach) ** 2)
    for axis in (0, 1):
        a = np.apply_along_axis(np.convolve, axis, a, bell / bell.sum(), "same")
    return a


# The fur is parted round the face, and the parting is a dark dent: there it is lifted to the fur further out.
picture = np.asarray(Image.open(fur).convert("RGB")).astype(float)
light = picture @ [0.2126, 0.7152, 0.0722]
bare, outside = np.asarray(features(3)) == 0, np.asarray(features(75)) == 0
around = soft(light * outside, 60) / np.maximum(soft(outside * 1.0, 60), 1e-3)
here = soft(light * bare, 14) / np.maximum(soft(bare * 1.0, 14), 1e-3)
near = soft(np.asarray(features(45)) / 255.0, 18)
lift = 1 + 0.75 * near * (np.clip(around / np.maximum(here, 1), 0.9, 1.6) - 1)
picture = Image.fromarray(np.clip(picture * lift[..., None], 0, 255).round().astype("uint8"))
picture.save(f"{out}/Assets/fur.png", optimize=True)
flat = picture.resize((4 * SIDE, 4 * SIDE))
pen = ImageDraw.Draw(flat)
INK = (12, 12, 13)

eyes = lights = ""
r, half = EYE_R * k, EYE_HALF * k
for side in (-1, 1):
    x, y = at(side * EYE_X, EYE_Z)
    eyes += f'<rect x="{x - r:.1f}" y="{y - half:.1f}" width="{2 * r:.1f}" height="{2 * half:.1f}" rx="{r:.1f}"/>'
    pen.rounded_rectangle([4 * v for v in (x - r, y - half, x + r, y + half)], 4 * r, INK)
    pen.circle((4 * (x - 0.3 * r), 4 * (y - half + 0.92 * r)), r, "white")  # a quarter of the eye's radius
    lights += f'<circle cx="{x - 0.3 * r:.1f}" cy="{y - half + 0.92 * r:.1f}" r="{0.25 * r:.1f}" fill="#fff"/>'
svg("eyes", eyes)
svg("lights", lights)

# The smile as an outline, not a stroke: Icon Composer fills shapes.
t = np.linspace(-1, 1, 49)
x, z = MOUTH_HALF * t, MOUTH_Z - MOUTH_HANG / 2 * (1 - t * t)
slope = np.stack([np.full_like(t, MOUTH_HALF), MOUTH_HANG * t], 1)
slope /= np.linalg.norm(slope, axis=1)[:, None]
across = np.stack([-slope[:, 1], slope[:, 0]], 1) * MOUTH_R
over = [at(*p) for p in np.stack([x, z], 1) + across]
under = [at(*p) for p in (np.stack([x, z], 1) - across)[::-1]]
arc = f"A{MOUTH_R * k:.1f} {MOUTH_R * k:.1f} 0 0 1 "


def run(points):
    return "L".join(f"{px:.1f} {py:.1f}" for px, py in points)


svg("smile", f'<path d="M{run(over)}{arc}{run(under)}{arc}{over[0][0]:.1f} {over[0][1]:.1f}Z"/>')
for px, py in (at(x[0], z[0]), at(x[-1], z[-1])):
    pen.circle((4 * px, 4 * py), 4 * MOUTH_R * k, INK)
pen.polygon([(4 * px, 4 * py) for px, py in over + under], INK)
if len(sys.argv) > 3:
    flat.resize((SIDE, SIDE), Image.LANCZOS).save(sys.argv[3])
