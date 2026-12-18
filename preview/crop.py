#!/usr/bin/python3 -I
"""crop.py <left> <top> <width> <height> < screen.ansi > part.ansi
crop.py blank <left> <top> <width> <height> < screen.ansi > screen.ansi   (the whole screen, that rectangle emptied:
                                                                            the CRM box holds real figures)
Cuts a rectangle (0-based cells) out of a `tmux capture-pane -e` screen, colours kept (capture.sh uses it to
show one tab with its title bar). Colour state runs on from line to line in such a capture, so it is tracked."""
import re
import sys
import unicodedata

BLANK = sys.argv[1] == "blank"
left, top, width, height = (int(a) for a in sys.argv[2 if BLANK else 1:][:4])
SGR = re.compile(r"\x1b\[([0-9;:]*)m")
OSC = re.compile(r"\x1b\][^\x07\x1b]*(\x07|\x1b\\)")   # hyperlinks and the like take no cell


def apply(state, params):
    p = [int(x) if x else 0 for x in re.split("[;:]", params)] if params else [0]
    i = 0
    while i < len(p):
        c = p[i]
        if c == 0:
            state.clear()
        elif c in (38, 48):
            n = 5 if i + 1 < len(p) and p[i + 1] == 2 else 3
            state["fg" if c == 38 else "bg"] = ";".join(str(x) for x in p[i:i + n])
            i += n - 1
        elif 30 <= c <= 37 or 90 <= c <= 97:
            state["fg"] = str(c)
        elif 40 <= c <= 47 or 100 <= c <= 107:
            state["bg"] = str(c)
        elif c == 39:
            state.pop("fg", None)
        elif c == 49:
            state.pop("bg", None)
        elif c in (1, 2, 3, 4, 5, 7, 9):
            state["a%d" % c] = str(c)
        elif c == 22:
            state.pop("a1", None); state.pop("a2", None)
        elif 23 <= c <= 29:
            state.pop("a%d" % (c - 20), None)
        i += 1


def sgr(state):
    return "\x1b[0m" + ("\x1b[" + ";".join(state.values()) + "m" if state else "")


if BLANK:
    text = sys.stdin.read()
    for row, line in enumerate(text.split("\n")):
        out, col, pos = [], 0, 0
        while pos < len(line):
            m = SGR.match(line, pos) or OSC.match(line, pos)
            if m:
                out.append(m.group(0)); pos = m.end()
                continue
            ch = line[pos]; pos += 1
            w = 2 if unicodedata.east_asian_width(ch) in ("W", "F") else (0 if unicodedata.combining(ch) or ch == "\ufe0f" else 1)
            out.append(" " * w if top <= row < top + height and left <= col < left + width else ch)
            col += w
        sys.stdout.write("".join(out) + ("\n" if row < text.count("\n") else ""))
    sys.exit(0)

state = {}
for row, line in enumerate(sys.stdin.read().split("\n")):
    out, col, pos, emitted = [], 0, 0, False
    keep = top <= row < top + height
    while pos < len(line):
        m = SGR.match(line, pos)
        if m:
            apply(state, m.group(1)); pos = m.end()
            if keep and emitted:
                out.append(sgr(state))
            continue
        m = OSC.match(line, pos)
        if m:
            pos = m.end()
            continue
        ch = line[pos]; pos += 1
        w = 2 if unicodedata.east_asian_width(ch) in ("W", "F") else (0 if unicodedata.combining(ch) or ch == "️" else 1)
        if keep and left <= col < left + width:
            if not emitted:
                out.append(sgr(state)); emitted = True
            out.append(ch)
        col += w
    if keep:
        sys.stdout.write("".join(out) + "\x1b[0m\n")
