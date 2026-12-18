"""📝 Hand-over note box (runs inside a tmux pop-up), opened by a right click on a tab.

usage: note.py <pane id>
Type the note (Enter = new line). Ctrl-S or Ctrl-D saves, Esc cancels, Ctrl-X clears the note.
Saving goes through note.sh; the box holds no logic of its own.
"""
import curses
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.realpath(__file__))
PANE = sys.argv[1] if len(sys.argv) > 1 else ""
NEW = "--new" in sys.argv[2:]         # start from a blank note (saving replaces the old one, Discard keeps it)
HELP = "Ctrl-S / ✓ save · Esc / ✕ discard · Ctrl-X delete the note · drag the ╱ corner to resize"
SAVE, DISCARD = " ✓ Save ", " ✕ Discard "
GRIP = ["      ╱", "    ╱ ╱", "  ╱ ╱ ╱", "╱ ╱ ╱ ╱"]   # four diagonal strokes in the bottom right corner: the resize handle


def note_sh(*args, stdin=None):
    return subprocess.run([os.path.join(HERE, "note.sh"), *args], input=stdin, capture_output=True, text=True)


def main(scr):
    curses.set_escdelay(25)
    curses.curs_set(1)
    curses.mousemask(curses.ALL_MOUSE_EVENTS)
    curses.use_default_colors()
    curses.init_pair(1, 245, -1)
    curses.init_pair(3, 240, -1)   # the grip: dim grey, subtle
    curses.init_pair(4, 231, 28)   # ✓ Save
    curses.init_pair(5, 231, 160)  # ✕ Discard
    text = "" if NEW else note_sh("get", PANE).stdout.rstrip("\n")
    msg = HELP
    while True:
        scr.erase()
        h, w = scr.getmaxyx()
        big = h >= 8 and w >= 36
        rows = max(1, h - (4 if big else 3))
        lines = []
        for ln in text.split("\n"):          # wrap to the box width
            while len(ln) > w - 2:
                lines.append(ln[: w - 2]); ln = ln[w - 2:]
            lines.append(ln)
        shown = lines[-rows:]
        for i, ln in enumerate(shown):
            scr.addstr(i + 1, 1, ln)
        scr.addstr(h - 2, 1, msg[: max(0, w - (10 if big else 2))], curses.color_pair(1))
        sx = 1                               # buttons on the bottom row (clickable)
        scr.addstr(h - 1, sx, SAVE, curses.color_pair(4) | curses.A_BOLD)
        dx = sx + len(SAVE) + 2
        scr.addstr(h - 1, dx, DISCARD, curses.color_pair(5) | curses.A_BOLD)
        btn = (sx, sx + len(SAVE), dx, dx + len(DISCARD))
        if big:                              # drag the corner of the popup (its border) to resize
            for i, g in enumerate(GRIP):
                try:
                    scr.insstr(h - len(GRIP) + i, w - len(g) - 1, g, curses.color_pair(3))
                except curses.error:
                    pass
        scr.move(len(shown), 1 + len(shown[-1]))
        scr.refresh()
        try:
            ch = scr.get_wch()
        except curses.error:
            continue
        if ch == curses.KEY_MOUSE:
            try:
                _, mx, my, _, bs = curses.getmouse()
            except curses.error:
                continue
            if my == h - 1 and bs & (curses.BUTTON1_PRESSED | curses.BUTTON1_CLICKED):
                if btn[0] <= mx < btn[1]:
                    ch = "\x13"
                elif btn[2] <= mx < btn[3]:
                    return
                else:
                    continue
            else:
                continue
        if ch in ("\x13", "\x04"):           # Ctrl-S / Ctrl-D
            if note_sh("set", PANE, stdin=text.strip("\n") + "\n").returncode == 0:
                return
            msg = "Could not save · Esc to close"
        elif ch == "\x1b":
            return
        elif ch == "\x18":                   # Ctrl-X
            note_sh("clear", PANE)
            return
        elif ch in ("\n", "\r", curses.KEY_ENTER):
            text += "\n"
        elif ch in (curses.KEY_BACKSPACE, "\x7f", "\b"):
            text = text[:-1]
        elif isinstance(ch, str) and (ch.isprintable() or ch == "\t"):
            text += ch.replace("\t", "    ")


if __name__ == "__main__":
    curses.wrapper(main)
