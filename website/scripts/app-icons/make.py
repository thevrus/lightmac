"""Make website/public/apps/<token>.png from Catalog/icons/<token>.heic on the macOS icon grid.

Every icon ends up with its body at 824 of 1024 px (Apple's template), so a row of icons reads as
one size: plates already on the grid are only cropped and scaled, full-bleed squares get the
grid's corner radius, and bare glyphs are set on a white plate.
Run from the repo root: python3 website/scripts/app-icons/make.py <token> [...]
"""
import subprocess, sys, tempfile
from PIL import Image, ImageDraw

C, B, R, OUT = 1024, 824, 185, 112  # canvas, body, corner radius, served size

def mask():
    m = Image.new("L", (B * 4, B * 4), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, B * 4 - 1, B * 4 - 1), R * 4, fill=255)
    return m.resize((B, B), Image.LANCZOS)

def make(token):
    with tempfile.TemporaryDirectory() as d:
        src = f"{d}/{token}.png"
        subprocess.run(["sips", "-s", "format", "png", "-Z", str(C), f"Catalog/icons/{token}.heic", "--out", src],
                       check=True, capture_output=True)
        im = Image.open(src).convert("RGBA")
    alpha = im.split()[3].point(lambda v: 255 if v > 24 else 0)
    im = im.crop(alpha.getbbox())
    a = im.split()[3].point(lambda v: 255 if v > 24 else 0)
    fill = sum(a.getdata()) / 255 / (im.width * im.height)
    square = abs(im.width - im.height) <= 0.04 * max(im.size)
    if square and fill > 0.9:  # a plate: scale its body onto the grid
        body = im.resize((B, B), Image.LANCZOS)
        if body.getpixel((2, 2))[3] > 128:  # square corners: round them like the grid
            a = Image.new("L", (B, B), 0)
            a.paste(body.split()[3], mask=mask())
            body.putalpha(a)
    else:  # a bare glyph: white plate, glyph two thirds of it
        k = B * 0.66 / max(im.size)
        g = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
        body = Image.new("RGBA", (B, B), (255, 255, 255, 255))
        body.paste(g, ((B - g.width) // 2, (B - g.height) // 2), g)
        body.putalpha(mask())
    canvas = Image.new("RGBA", (C, C), (0, 0, 0, 0))
    canvas.paste(body, ((C - B) // 2,) * 2, body)
    canvas.resize((OUT, OUT), Image.LANCZOS).save(f"website/public/apps/{token}.png", optimize=True)
    print(token, "plate" if square and fill > 0.9 else "glyph", round(fill, 2))

for t in sys.argv[1:]:
    make(t)
