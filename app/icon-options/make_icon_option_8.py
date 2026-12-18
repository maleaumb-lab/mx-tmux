import sys
from make_icon_option_7 import *


def draw():
    """Option 8, Night Stack: option 6 colours on three cascading terminal windows."""
    return draw_stack((58, 59, 63, 255), (14, 14, 16, 255), (0, 0, 0, 255), (0, 0, 0, 255),
                      (46, 204, 96, 255), None, (214, 216, 218, 255), back_dim=0.0)


if __name__ == "__main__":
    finish(draw())
