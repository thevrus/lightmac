r"""Puts the face of live.py's render on its ball: the one picture of the mascot, for the app and the website.

    uv run --no-project --with pillow --with numpy design/mascot/atlas.py <renders folder> \
        Sources/ClmApp/Resources/PlushFur.png website/public/plush-fur-light.webp

The face never changes (owner, 2026-12-29): open eyes and a quiet smile, no blink and no wider grin. The patch round
each eye and the smile keeps its fur and fades out, lifted to how light the ball is there. The app's picture is
512 px with a body of 460; the website's has the renders' whole frame round it, 768 parts for a body of 460, is
lighter, its strands stronger, with a faint rim: on a white page the lit edges would vanish and dent the ball.
"""
import sys

import numpy as np
from PIL import Image

SIDE, BALL = 768, 512
PART = 460 / 76  # pixels in one part of the app's 100-part box
EYE, MOUTH = (88, 136), (132, 60)
EYE_AT, MOUTH_AT = (9 * PART, -9 * PART), (0, 6.6 * PART)  # from the ball's middle, y down

folder, app, website = sys.argv[1:4]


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

    The parted fur is darker than the ball's, a grey halo on the ball. So past the thin shadow at the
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


light, cover = ball = load("ball")
light = light.copy()


def put(at, size, distance, full, gone):
    left, top = round(SIDE / 2 + at[0] - size[0] / 2), round(SIDE / 2 + at[1] - size[1] / 2)
    here = np.s_[top:top + size[1], left:left + size[0]]
    lit, shown = patch(face, ball, at, size, distance, full, gone)
    light[here] = light[here] * (1 - shown) + lit * shown


face = load("face-0")
r, half = 3.6 * PART, 7.4 * PART
for cx in (-EYE_AT[0], EYE_AT[0]):
    put((cx, EYE_AT[1]), EYE,
        lambda x, y: np.hypot(x - cx, np.maximum(abs(y - EYE_AT[1]) - (half - r), 0)) - r, 7, 19)
t = np.linspace(-1, 1, 81)
wide, hang = 6.82 * PART, 1.53 * PART  # live.py's smile(0)
put(MOUTH_AT, MOUTH, lambda x, y: np.hypot(
    x[..., None] - wide * t, y[..., None] - 5.2 * PART - hang * (1 - t * t)).min(2) - 0.64 * PART, 4, 13)

# Shaded fur is lifted, or the ball's foot goes grey on a light page. Eyes and smile are darker than any fur: they stay.
t = np.clip((light - 0.22) / 0.2, 0, 1)
light = light + (light**0.62 - light) * t * t * (3 - 2 * t)
whole = np.stack([light, cover], 2)
whole[cover < 0.004] = 0
picture = Image.fromarray((whole * 255).round().astype("uint8"))
edge = (SIDE - BALL) // 2
assert cover[:edge].max() < 0.02 and cover[:, :edge].max() < 0.02, "hairs reach past the crop"
picture.crop((edge, edge, edge + BALL, edge + BALL)).save(app, optimize=True)
y, x = np.mgrid[0:SIDE, 0:SIDE] + 0.5 - SIDE / 2
t = np.clip((light - 0.22) / 0.2, 0, 1)
bright = light + (light**0.6 - light) * t * t * (3 - 2 * t)
# Shown small, the strands would blur into smooth clay: they are drawn stronger. Eyes and smile are left out of it.
fur = np.clip((light - 0.3) / 0.2, 0, 1) * np.clip((cover - 0.3) / 0.5, 0, 1)
for reach, strength in ((3, 0.8), (9, 0.5)):
    bright = bright + strength * fur * (light - soft(light * fur, reach) / np.maximum(soft(fur, reach), 0.05))
bright = np.clip(bright, 0, 1)
t = np.clip((np.hypot(x, y) / 230 - 0.7) / 0.32, 0, 1)
whole[..., 0] = np.where(cover < 0.004, 0, bright * (1 - 0.05 * t * t * (3 - 2 * t)))
Image.fromarray((whole * 255).round().astype("uint8")).resize((640, 640), Image.LANCZOS).convert("RGBA").save(website, quality=88, method=6)
