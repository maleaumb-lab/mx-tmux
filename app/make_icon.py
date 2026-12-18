"""MultitaskTmux icon: a Terminal-style tile split into the board's 3x3 grid by thin lines, >_ in the top-left cell."""
import sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter

S = 1024
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))

# soft shadow
sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(sh).rounded_rectangle([92, 112, S - 92, S - 72], radius=190, fill=(0, 0, 0, 110))
img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(26)))

# aluminium bezel with a vertical gradient
bezel = Image.new("RGBA", (S, S), (0, 0, 0, 0))
grad = Image.new("RGBA", (S, S))
gd = ImageDraw.Draw(grad)
for y in range(S):
    v = int(232 - 70 * y / S)
    gd.line([(0, y), (S, y)], fill=(v, v, v + 4, 255))
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([90, 90, S - 90, S - 90], radius=185, fill=255)
bezel.paste(grad, (0, 0), mask)
img.alpha_composite(bezel)

# screen
d = ImageDraw.Draw(img)
x0, y0, x1, y1 = 134, 134, S - 134, S - 134
d.rounded_rectangle([x0, y0, x1, y1], radius=140, fill=(24, 25, 28, 255))

# 3x3 grid, very thin lines
line = (92, 96, 104, 255)
w = 5
for i in (1, 2):
    x = x0 + (x1 - x0) * i // 3
    y = y0 + (y1 - y0) * i // 3
    d.rectangle([x - w // 2, y0 + 10, x + w // 2, y1 - 10], fill=line)
    d.rectangle([x0 + 10, y - w // 2, x1 - 10, y + w // 2], fill=line)

# >_ in the top-left cell
cell = (x1 - x0) // 3
try:
    font = ImageFont.truetype("/System/Library/Fonts/Menlo.ttc", 118, index=1)  # Menlo Bold
except OSError:
    font = ImageFont.load_default()
d.text((x0 + cell * 0.22, y0 + cell * 0.24), ">_", font=font, fill=(236, 236, 236, 255))

img.save(sys.argv[1])
