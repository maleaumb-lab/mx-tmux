"""📝 Note card: a small read-only card pinned on a tab (a floating pane made by note.sh).

usage: note_card.py <pane id of the tab>
Shows the tab's hand-over note (its Hide / New / Delete buttons are in the pane border, see style.sh). The card never keeps the keyboard:
any key or click that is not the button hands the focus back to its tab.
"""
import curses
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.realpath(__file__))
PANE = sys.argv[1] if len(sys.argv) > 1 else ""


def note_sh(*args):
    return subprocess.run([os.path.join(HERE, "note.sh"), *args], capture_output=True, text=True)


def refocus():
    subprocess.run(["tmux", "select-pane", "-t", PANE], capture_output=True)


def main(scr):
    curses.curs_set(0)
    curses.set_escdelay(25)
    curses.mousemask(curses.ALL_MOUSE_EVENTS)
    curses.use_default_colors()
    curses.init_pair(1, 245, -1)
    curses.init_pair(2, 231, 238)
    scr.timeout(1500)
    seen = None
    while True:
        text = note_sh("get", PANE).stdout.rstrip("\n")
        if not text.strip():
            return                                   # the note was deleted: the card goes
        scr.erase()
        h, w = scr.getmaxyx()
        lines = []
        for ln in text.split("\n"):
            while len(ln) > w - 2:
                lines.append(ln[: w - 2]); ln = ln[w - 2:]
            lines.append(ln)
        for i, ln in enumerate(lines[: max(0, h)]):
            scr.addstr(i, 1, ln)
        scr.refresh()
        try:
            ch = scr.get_wch()
        except curses.error:
            continue                                  # timeout: redraw (the note may have been edited)
        if ch == curses.KEY_MOUSE:
            try:
                _, mx, my, _, bs = curses.getmouse()
            except curses.error:
                continue
            if bs & (curses.BUTTON1_PRESSED | curses.BUTTON1_CLICKED):
                refocus()
        elif ch != curses.KEY_RESIZE:
            refocus()


if __name__ == "__main__":
    curses.wrapper(main)
