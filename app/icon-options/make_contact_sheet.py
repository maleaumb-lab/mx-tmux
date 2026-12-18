import subprocess, sys, os
from PIL import Image, ImageDraw, ImageFont
here = os.path.dirname(os.path.abspath(__file__))
cur = os.path.join(here, "current.png")
subprocess.run([sys.executable, os.path.join(here, "..", "make_icon.py"), cur], check=True)
items = [("Current", cur)] + [(str(i), os.path.join(here, f"option_{i}.png")) for i in range(1, 11)]
f = ImageFont.truetype("/System/Library/Fonts/Menlo.ttc", 22)
cw, pad, lab = 270, 20, 34
rowh = 256 + 24 + 64 + 24 + 32
W = len(items) * (cw) + pad
sheet = Image.new("RGBA", (W, rowh * 2 + 2 * pad), (0, 0, 0, 255))
for r, bg in enumerate(((244, 244, 246, 255), (28, 28, 30, 255))):
    y0 = r * (rowh + pad)
    ImageDraw.Draw(sheet).rectangle([0, y0, W, y0 + rowh + (pad if r == 0 else 0)], fill=bg)
    fg = (30, 30, 30) if r == 0 else (230, 230, 230)
    for i, (name, p) in enumerate(items):
        im = Image.open(p).convert("RGBA")
        x = pad // 2 + i * cw + 7
        d = ImageDraw.Draw(sheet)
        d.text((x + 128, y0 + 10), name, font=f, fill=fg, anchor="mt")
        sheet.alpha_composite(im.resize((256, 256), Image.LANCZOS), (x, y0 + lab))
        sheet.alpha_composite(im.resize((64, 64), Image.LANCZOS), (x + 20, y0 + lab + 256 + 12))
        sheet.alpha_composite(im.resize((32, 32), Image.LANCZOS), (x + 140, y0 + lab + 256 + 12 + 16))
sheet.convert("RGB").save(os.path.join(here, "contact_sheet.png"))
os.remove(cur)
