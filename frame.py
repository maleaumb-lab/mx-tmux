"""Wrap the dashboard text in a heavy frame (┏━┓┃┗━┛) drawn just inside the pane edge.
Next to tmux's thin border it reads as a thicker outline: the dashboard stands out from the tabs.
stdin: ANSI text. argv: pane width, pane height, colour as an SGR tail ("5;220" or "2;r;g;b"), or "none":
no frame, only a blank margin in its place (the text keeps the same room, tmux's own border is the outline),
or "line:<colour>": the same, with a straight line in that colour on the top row.
Prints exactly <height> lines (bottom, then top line give way when the content needs them), each <width> columns, with no trailing newline (no scroll)."""
import re, sys, unicodedata
ANSI = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
def cw(ch):   # the logos (U+1CE1A..1CE21) take one column each, whatever this Python says
    return 2 if unicodedata.east_asian_width(ch) in "WF" and not "\U0001CE1A" <= ch <= "\U0001CE2F" else 0 if unicodedata.combining(ch) else 1
def fit(s, w):
    out, used, i = [], 0, 0
    while i < len(s):
        m = ANSI.match(s, i)
        if m:
            if m.group().endswith("m"): out.append(m.group())   # keep colours, drop cursor/erase codes
            i = m.end(); continue
        c = s[i]
        if used + cw(c) > w: break
        out.append(c); used += cw(c); i += 1
    return "".join(out) + "\x1b[0m" + " " * (w - used)
W, H, col = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
line = col[5:] if col.startswith("line:") else ""
if line: col = "none"
C, N = ("", "") if col == "none" else (f"\x1b[38;{col}m", "\x1b[0m")
lines = sys.stdin.read().rstrip("\n").split("\n")
iw = max(W - 2, 0)
# tight on space (banner, 8 tabs): the content wins: the bottom line goes first, then the top line
bottom = len(lines) <= H - 2
top = len(lines) <= H - 1
ih = max(H - bottom - top, 0)
body = [fit(l, iw) for l in lines[:ih]] + [" " * iw] * max(0, ih - len(lines))
if col == "none":
    rows = ([f"\x1b[38;{line}m" + "─" * W + "\x1b[0m" if line else " " * W] if top else []) + [" " + b + " " for b in body] + ([" " * W] if bottom else [])
else:
    rows = ([C + "┏" + "━" * iw + "┓" + N] if top else []) + [C + "┃" + N + b + C + "┃" + N for b in body] + ([C + "┗" + "━" * iw + "┛" + N] if bottom else [])
sys.stdout.write("\n".join(rows[:H]))
