import sys
from make_icon_option_2 import *


def draw_stack(bez_top, bez_bot, screen_top, screen_bot, line, accent, text, glow=None, back_dim=0):
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    size, step, bez = 640, 92, 38
    x0 = 100
    wins = [(x0 + i * step, x0 + i * step) for i in range(3)]
    for i, (ox, oy) in enumerate(wins):
        front = i == 2
        body = (ox, oy, ox + size, oy + size)
        bm = mask_rrect(body, 120)
        drop_shadow(img, bm, dy=10, blur=16, alpha=150)
        # back windows are dimmed a little so the front reads first
        dim = 0 if front else back_dim * (2 - i + 1) / 2
        def tint(c):
            return tuple(int(v * (1 - dim)) for v in c[:3]) + (255,)
        fill(img, vgrad(tint(bez_top), tint(bez_bot), body), bm)
        fill(img, (255, 255, 255, 70), ImageChops.subtract(bm, ImageChops.offset(bm, 0, px(3))))
        scr = (ox + bez, oy + bez, ox + size - bez, oy + size - bez)
        sm = mask_rrect(scr, 84)
        fill(img, vgrad(tint(screen_top), tint(screen_bot), scr), sm)
        if not front:
            # title-bar hint on the visible top strip: a short prompt tick
            d = ImageDraw.Draw(img)
            tx, ty = ox + bez + 46, oy + bez + 24
            d.rounded_rectangle([px(tx), px(ty - 6), px(tx + 46), px(ty + 6)], radius=px(6),
                                fill=tuple(int(v * (1 - dim)) for v in line[:3]) + (255,))
    ox, oy = wins[2]
    scr = (ox + bez, oy + bez, ox + size - bez, oy + size - bez)
    sm = mask_rrect(scr, 84)
    if accent:
        c = cell(scr, 1, 1)
        cm = Image.new("L", (W, W), 0)
        ImageDraw.Draw(cm).rectangle([px(v) for v in c], fill=255)
        fill(img, accent + (34,), cm)
    grid_lines(img, scr, 4, line, mask=sm)
    if accent:
        c = cell(scr, 1, 1)
        cx, cy = (c[0] + c[2]) / 2, (c[1] + c[3]) / 2
        d = ImageDraw.Draw(img)
        for i, col in enumerate(((76, 200, 110), (229, 181, 58), (90, 150, 240))):
            x = cx + (i - 1) * 40
            r = 11
            d.ellipse([px(x - r), px(cy - r), px(x + r), px(cy + r)], fill=col + (255,))
    prompt(img, cell(scr, 0, 0), 124, text, anchor=(0.10, 0.53))
    return img


def draw():
    """Option 7, Graphite Stack: option 2 colours on three cascading terminal windows."""
    return draw_stack((86, 88, 94, 255), (40, 41, 46, 255), (22, 23, 26, 255), (10, 10, 12, 255),
                      (96, 100, 110, 255), (229, 181, 58), (240, 238, 232, 255), back_dim=0.0)


if __name__ == "__main__":
    finish(draw())
