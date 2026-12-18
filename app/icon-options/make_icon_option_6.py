import sys
from make_icon_option_2 import *

GREEN = (46, 204, 96, 255)
GREY = (214, 216, 218, 255)
GRID_GREY = (110, 114, 122, 255)


def draw():
    """Option 6, Night Terminal: black bezel, black screen, thin grey 3x3 grid, green >_ top-left."""
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    body = (100, 100, 924, 924)
    bm = mask_squircle(body)
    drop_shadow(img, bm, dy=12, blur=20, alpha=140)
    fill(img, vgrad((58, 59, 63, 255), (14, 14, 16, 255), body), bm)
    fill(img, (255, 255, 255, 60), ImageChops.subtract(bm, ImageChops.offset(bm, 0, px(3))))
    scr = (150, 150, 874, 874)
    sm = mask_rrect(scr, 116)
    fill(img, (0, 0, 0, 255), sm)
    grid_lines(img, scr, 4, GRID_GREY, mask=sm)
    prompt(img, cell(scr, 0, 0), 164, GREEN, anchor=(0.11, 0.53))
    return img


if __name__ == "__main__":
    finish(draw())
