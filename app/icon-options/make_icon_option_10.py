import sys
from make_icon_option_7 import *


def draw():
    """Option 10, Night Stack II: new option 6 colours (grey grid, green >_) on three cascading windows."""
    return draw_stack((58, 59, 63, 255), (14, 14, 16, 255), (0, 0, 0, 255), (0, 0, 0, 255),
                      (110, 114, 122, 255), None, (46, 204, 96, 255), back_dim=0.0)


if __name__ == "__main__":
    finish(draw())
