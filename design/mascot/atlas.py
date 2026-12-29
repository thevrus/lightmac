"""Packs the renders of live.py into the one picture the app draws its mascot from.

    uv run --no-project --with pillow --with numpy design/mascot/atlas.py <renders folder> Sources/ClmApp/Resources/PlushFur.png

The faceless ball is at the upper left; right of it each eye at 8 steps of a blink (left eye, right eye, next step);
under both, the smile at 8 steps. A patch keeps the fur round its eye and fades out, so it melts into the ball's own
fur wherever it moves. The places here are read by Sources/ClmApp/Design/Plush.swift: change them together.
"""
import sys

import numpy as np
from PIL import Image

SIDE, BALL, STEPS = 768, 512, 8
PART = 460 / 76  # pixels in one part of the app's 100-part box
EYE, MOUTH = (88, 136), (132, 60)
EYE_AT, MOUTH_AT = (9 * PART, -9 * PART), (0, 6.6 * PART)  # from the ball's middle, y down

folder, out = sys.argv[1], sys.argv[2]


def load(name):
    """At half size, colours weighed by their cover so no dark fringe appears; as light and cover, 0 to 1."""
    picture = np.asarray(Image.open(f"{folder}/{name}.png").convert("RGBA")).astype(float) / 255
    k = picture.shape[0] // SIDE
    light, cover = picture[..., :3] @ [0.2126, 0.7152, 0.0722], picture[..., 3]

    def shrink(a):
        return a.reshape(SIDE, k, SIDE, k).mean((1, 3))

    total = shrink(cover)
    return shrink(light * cover) / np.maximum(total, 1e-6), total


def soft(a, reach=6):
    """A wide blur, by the same bell curve down and across."""
    bell = np.exp(-0.5 * (np.arange(-3 * reach, 3 * reach + 1) / reach) ** 2)
    for axis in (0, 1):
        a = np.apply_along_axis(np.convolve, axis, a, bell / bell.sum(), "same")
    return a


def patch(face, ball, at, size, distance, full, gone):
    """The part of `face` round `at`: solid up to `full` px from the feature, clear from `gone` px on.

    The parted fur is darker than the ball's, a grey halo once the patch moves. So past the thin shadow at the
    feature's edge it is lifted to how light the ball is there."""
    y, x = np.mgrid[0:SIDE, 0:SIDE] + 0.5 - SIDE / 2
    left, top = round(SIDE / 2 + at[0] - size[0] / 2), round(SIDE / 2 + at[1] - size[1] / 2)
    room = 60  # wider than the blur, so the edge of the work never shows
    near = np.s_[top - room:top + size[1] + room, left - room:left + size[0] + room]
    away = distance(x[near], y[near])
    fur = (away > 1.5).astype(float)
    lift = soft(ball[0][near]) / np.maximum(soft(face[0][near] * fur) / np.maximum(soft(fur), 1e-3), 1e-3)
    t = np.clip(away / 6, 0, 1)
    light = face[0][near] * (1 + (np.clip(lift, 0.8, 1.7) - 1) * t * t * (3 - 2 * t))
    t = np.clip((gone - away) / (gone - full), 0, 1)
    middle = np.s_[room:-room, room:-room]
    return np.clip(light, 0, 1)[middle], (t * t * (3 - 2 * t))[middle]


sheet = np.zeros((BALL + MOUTH[1], BALL + 6 * EYE[0] + 16, 2))


def put(x, y, light, cover):
    sheet[y:y + light.shape[0], x:x + light.shape[1]] = np.stack([light, cover], 2)


cut = slice((SIDE - BALL) // 2, (SIDE + BALL) // 2)
ball = light, cover = load("ball")
edge = cover.copy()
edge[cut, cut] = 0
assert edge.max() < 0.02, "hairs reach past the crop"
put(0, 0, light[cut, cut], cover[cut, cut])

for step in range(STEPS):
    face = load(f"face-{step}")
    half = 7.4 * (1 - 0.9 * step / (STEPS - 1)) * PART
    r = min(3.6 * PART, half)
    middle = EYE_AT[1] + 0.84 * (7.4 * PART - half)
    flat = 3.6 * PART - r
    for side in (0, 1):
        cx = EYE_AT[0] * (2 * side - 1)

        def eye(x, y):
            return np.hypot(np.maximum(abs(x - cx) - flat, 0), np.maximum(abs(y - middle) - (half - r), 0)) - r

        slot = step * 2 + side
        put(BALL + slot % 6 * EYE[0], slot // 6 * EYE[1], *patch(face, ball, (cx, EYE_AT[1]), EYE, eye, 7, 19))
    cheer = 0.3 + 0.32 * step / (STEPS - 1)
    wide, hang = (6.4 + 1.4 * cheer) * PART, max(3, min(6.2, 10.2 * cheer)) / 2 * PART
    t = np.linspace(-1, 1, 81)

    def mouth(x, y):
        px, py = wide * t, 5.2 * PART + hang * (1 - t * t)
        return np.hypot(x[..., None] - px, y[..., None] - py).min(2) - 0.64 * PART

    put(step * MOUTH[0], BALL, *patch(face, ball, MOUTH_AT, MOUTH, mouth, 4, 13))

# Shaded fur is lifted, or the ball's foot goes grey on a light page. Eyes and smile are darker than any fur: they stay.
light = sheet[..., 0]
t = np.clip((light - 0.22) / 0.2, 0, 1)
sheet[..., 0] = light + (light**0.62 - light) * t * t * (3 - 2 * t)
sheet[sheet[..., 1] < 0.004] = 0
Image.fromarray((sheet * 255).round().astype("uint8"), "LA").save(out, optimize=True)
print(out, sheet.shape[1], "x", sheet.shape[0])
