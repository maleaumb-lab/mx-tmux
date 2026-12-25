#!/usr/bin/env python3
"""Draws the Perplexity logo in braille dots for the start screen of a Perplexity tab: pplx_logo.txt, biggest first, one blank
line between sizes. Only needed when the logo changes: uv run --with pillow app/logos/build_art.py"""
import pathlib

from PIL import Image, ImageDraw, ImageFont

D = pathlib.Path(__file__).parent
BITS = [[0x01, 0x08], [0x02, 0x10], [0x04, 0x20], [0x40, 0x80]]


def art(rows):
    font = ImageFont.truetype(str(D / "MXTmuxLogos.ttf"), 1600)
    img = Image.new("L", (3000, 3000), 0)
    ImageDraw.Draw(img).text((300, 300), "\U0001CE20\U0001CE21", font=font, fill=255)
    img = img.crop(img.getbbox())
    h = rows * 4
    w = round(img.width * h / img.height / 2) * 2
    img = img.resize((w, h), Image.BOX)
    out = []
    for y in range(0, h, 4):
        out.append("".join(chr(0x2800 + sum(BITS[j][i] for j in range(4) for i in range(2) if img.getpixel((x + i, y + j)) > 105))
                           for x in range(0, w, 2)).replace("\u2800", " ").rstrip())
    return "\n".join(out)


text = "\n\n".join(art(n) for n in (18, 13, 8)) + "\n"
(D / "pplx_logo.txt").write_text(text)
print(text)
