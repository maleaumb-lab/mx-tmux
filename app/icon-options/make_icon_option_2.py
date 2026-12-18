import sys, math
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageChops

S = 1024          # output size
K = 2             # supersampling factor
W = S * K         # working canvas


def px(v):
    """1024-space value to working-canvas pixels."""
    return int(round(v * K))


def squircle_pts(x0, y0, x1, y1, n=5.0, steps=720):
    """Continuous-corner rounded square (superellipse), like the macOS 11+ icon body."""
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    a, b = (x1 - x0) / 2, (y1 - y0) / 2
    pts = []
    for i in range(steps):
        t = 2 * math.pi * i / steps
        c, s = math.cos(t), math.sin(t)
        pts.append((cx + a * math.copysign(abs(c) ** (2 / n), c),
                    cy + b * math.copysign(abs(s) ** (2 / n), s)))
    return pts


def mask_squircle(box, n=5.0):
    m = Image.new("L", (W, W), 0)
    ImageDraw.Draw(m).polygon(squircle_pts(*[px(v) for v in box], n=n), fill=255)
    return m


def mask_rrect(box, r):
    m = Image.new("L", (W, W), 0)
    ImageDraw.Draw(m).rounded_rectangle([px(v) for v in box], radius=px(r), fill=255)
    return m


def vgrad(top, bottom, box=None):
    """Vertical RGBA gradient over the canvas (or over the y-range of box)."""
    g = Image.new("RGBA", (W, W))
    d = ImageDraw.Draw(g)
    ya, yb = (0, W) if box is None else (px(box[1]), px(box[3]))
    for y in range(W):
        t = min(1, max(0, (y - ya) / max(1, yb - ya)))
        d.line([(0, y), (W, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(4)))
    return g


def fill(img, src, mask):
    """Composite src (Image or RGBA tuple) through mask."""
    if isinstance(src, tuple):
        src = Image.new("RGBA", (W, W), src)
    layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    layer.paste(src, (0, 0), mask)
    img.alpha_composite(layer)


def drop_shadow(img, mask, dy=12, blur=22, alpha=90):
    sh = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    m = ImageChops.offset(mask, 0, px(dy)).point(lambda v: v * alpha // 255)
    sh.putalpha(m)
    img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(px(blur))))


def font(size, bold=True):
    for path, idx in (("/System/Library/Fonts/Menlo.ttc", 1 if bold else 0),
                      ("/System/Library/Fonts/SFNSMono.ttf", 0)):
        try:
            return ImageFont.truetype(path, px(size), index=idx)
        except OSError:
            pass
    return ImageFont.load_default()


def prompt(img, cell_box, size, color, glow=None, glow_blur=10, anchor=(0.20, 0.50)):
    """Draw '>_' left-aligned, vertically centred in cell_box (1024 space)."""
    f = font(size)
    x0, y0, x1, y1 = cell_box
    x = px(x0 + (x1 - x0) * anchor[0])
    y = px(y0 + (y1 - y0) * anchor[1])
    if glow:
        g = Image.new("RGBA", (W, W), (0, 0, 0, 0))
        ImageDraw.Draw(g).text((x, y), ">_", font=f, fill=glow, anchor="lm")
        img.alpha_composite(g.filter(ImageFilter.GaussianBlur(px(glow_blur))))
    ImageDraw.Draw(img).text((x, y), ">_", font=f, fill=color, anchor="lm",
                             stroke_width=px(4), stroke_fill=color)


def grid_lines(img, box, width, color, inset=0, mask=None):
    """Two vertical + two horizontal lines splitting box into 3x3."""
    x0, y0, x1, y1 = box
    layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    hw = width / 2
    for i in (1, 2):
        x = x0 + (x1 - x0) * i / 3
        y = y0 + (y1 - y0) * i / 3
        d.rectangle([px(x - hw), px(y0 + inset), px(x + hw), px(y1 - inset)], fill=color)
        d.rectangle([px(x0 + inset), px(y - hw), px(x1 - inset), px(y + hw)], fill=color)
    if mask is not None:
        a = ImageChops.multiply(layer.getchannel("A"), mask)
        layer.putalpha(a)
    img.alpha_composite(layer)


def cell(box, c, r):
    x0, y0, x1, y1 = box
    w, h = (x1 - x0) / 3, (y1 - y0) / 3
    return (x0 + c * w, y0 + r * h, x0 + (c + 1) * w, y0 + (r + 1) * h)


def finish(img):
    out = img.resize((S, S), Image.LANCZOS)
    out.save(sys.argv[1] if len(sys.argv) > 1 else "icon.png")

def draw():
    """Option 2, Graphite Board: dark-mode bezel, centre dashboard cell hinted with gold + status dots."""
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    body = (100, 100, 924, 924)
    bm = mask_squircle(body)
    drop_shadow(img, bm, dy=12, blur=20, alpha=130)
    fill(img, vgrad((86, 88, 94, 255), (40, 41, 46, 255), body), bm)
    fill(img, (255, 255, 255, 70), ImageChops.subtract(bm, ImageChops.offset(bm, 0, px(3))))
    scr = (150, 150, 874, 874)
    sm = mask_rrect(scr, 116)
    fill(img, vgrad((22, 23, 26, 255), (10, 10, 12, 255), scr), sm)
    c = cell(scr, 1, 1)
    # warm centre: soft gold wash, clipped to the centre cell
    cm = Image.new("L", (W, W), 0)
    ImageDraw.Draw(cm).rectangle([px(v) for v in c], fill=255)
    fill(img, (229, 181, 58, 34), cm)
    grid_lines(img, scr, 4, (96, 100, 110, 255), mask=sm)
    # three status dots (green / red / blue) centred in the dashboard cell
    d = ImageDraw.Draw(img)
    cx, cy = (c[0] + c[2]) / 2, (c[1] + c[3]) / 2
    for i, col in enumerate(((76, 200, 110), (229, 181, 58), (90, 150, 240))):
        x = cx + (i - 1) * 52
        r = 15
        d.ellipse([px(x - r), px(cy - r), px(x + r), px(cy + r)], fill=col + (255,))
    prompt(img, cell(scr, 0, 0), 164, (240, 238, 232, 255), anchor=(0.11, 0.53))
    return img


if __name__ == "__main__":
    finish(draw())
