"""Lay the banner dashboard out: what waits for a click (buttons, notes, helpers) | the panels box.
stdin: the two sections separated by \x1e. argv: total width, max rows. Nothing waits: the panels get the whole width.
The left side takes the width it needs (at least 35%) and is never cut before the panels."""
import re, sys, unicodedata
ANSI = re.compile(r"\x1b\[[0-9;]*m")
def cw(ch):   # the logos (U+1CE1A..1CE21) take one column each, whatever this Python says
    return 2 if unicodedata.east_asian_width(ch) in "WF" and not "\U0001CE1A" <= ch <= "\U0001CE2F" else 0 if unicodedata.combining(ch) else 1
def vis(s):
    return sum(cw(c) for c in ANSI.sub("", s))
def fit(s, w):
    """Truncate to w visible columns (keeping colour codes), then pad."""
    out, used, i = [], 0, 0
    while i < len(s):
        m = ANSI.match(s, i)
        if m:
            out.append(m.group()); i = m.end(); continue
        c = s[i]
        if used + cw(c) > w:
            break
        out.append(c); used += cw(c); i += 1
    return "".join(out) + "\x1b[0m" + " " * (w - used)
W, H = int(sys.argv[1]), int(sys.argv[2])
parts = (sys.stdin.read().split("\x1e") + [""])[:2]
board, crm = [p.strip("\n").split("\n") for p in parts]
sep = " \x1b[38;5;240m│\x1b[0m "
out = []
if not any(vis(l) for l in board):
    out = [fit(l, W) + "\x1b[K" for l in crm[:H]]
else:
    w1 = min(max(int(W * 0.35), max(vis(l) for l in board)), max(W - 15, 0)); w2 = max(W - w1 - 3, 0)
    for r in range(min(max(len(board), len(crm)), H)):
        get = lambda col: col[r] if r < len(col) else ""
        out.append(fit(get(board), w1) + sep + fit(get(crm), w2) + "\x1b[K")
sys.stdout.write("\n".join(out))   # no trailing newline: a full pane must not scroll
