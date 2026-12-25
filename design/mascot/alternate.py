"""The icons a person can pick in Settings, as Icon Composer documents: the winking mascot on each colour.

    uv run --no-project --with pillow --with numpy design/mascot/alternate.py <wink.png> <out folder> <name:top:foot>...

Writes <name>.icon for each; colours are hex. Only a patch of shade in the fur is evened out here; alternates.sh has the system draw the shape and edge.
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

picture, out, *colours = sys.argv[1:]
image = Image.open(picture).convert("RGBA").resize((1024, 1024), Image.LANCZOS)
pixels = np.asarray(image).astype(float)
light, alpha = pixels[..., :3] @ [0.2126, 0.7152, 0.0722], pixels[..., 3] / 255


def soft(a, reach):
    """A Gaussian blur, the edge pixels carried on past the edge."""
    pad = 3 * reach
    a = np.pad(a, pad, mode="edge")
    across, down = np.fft.rfftfreq(a.shape[1]), np.fft.fftfreq(a.shape[0])[:, None]
    bell = np.exp(-2 * (np.pi * reach) ** 2 * (across**2 + down**2))
    return np.fft.irfft2(np.fft.rfft2(a) * bell, a.shape)[pad:-pad, pad:-pad]


# The fur alone: the face, and what lies close round it, say nothing of how light the fur is.
ink = Image.fromarray(((light < 95) & (alpha > 0.9)).astype("uint8") * 255).filter(ImageFilter.MedianFilter(5))
fur = (np.asarray(ink.filter(ImageFilter.MaxFilter(25))) == 0) * alpha
here = soft(light * fur, 26) / np.maximum(soft(fur, 26), 1e-3)
round_about = soft(light * fur, 150) / np.maximum(soft(fur, 150), 1e-3)
lift = np.clip(round_about / np.maximum(here, 1), 1, 1.35)
pixels[..., :3] *= (1 + (lift - 1) * 0.85 * np.clip(soft(fur, 6), 0, 1))[..., None]

mascot = Image.fromarray(np.clip(pixels, 0, 255).round().astype("uint8"))


def colour(hex6):
    return "srgb:" + ",".join(f"{int(hex6[i:i + 2], 16) / 255:.5f}" for i in (0, 2, 4)) + ",1.00000"


for each in colours:
    name, top, foot = each.split(":")
    icon = f"{out}/{name}.icon"
    os.makedirs(f"{icon}/Assets")
    mascot.save(f"{icon}/Assets/wink.png")
    with open(f"{icon}/icon.json", "w") as file:
        json.dump({
            "fill": {"linear-gradient": [colour(top), colour(foot)], "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 0.55}}},
            "groups": [{
                "name": "mascot", "layers": [{"name": "wink", "image-name": "wink.png", "glass": False}],
                "translucency": {"enabled": False, "value": 0}, "shadow": {"kind": "none", "opacity": 0}, "specular": False,
            }],
            "supported-platforms": {"squares": ["macOS"]},
        }, file, indent=2)
