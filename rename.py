"""✎ Rename box (runs inside a tmux pop-up).

usage: rename.py <pane id | board>
Type a name and press Enter to save, Esc to cancel.
✳ (click it, or press Tab) asks Claude (Haiku) for a name from the conversation and applies it at once.
All saving goes through name.sh, so the box holds no logic of its own.
"""
import curses
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.realpath(__file__))
TARGET = sys.argv[1] if len(sys.argv) > 1 else "board"
HELP = "Enter save · Esc cancel · ✳ ask Claude (click or Tab)"


def name_sh(*args, timeout=None):
    return subprocess.run([os.path.join(HERE, "name.sh"), *args], capture_output=True, text=True, timeout=timeout)


def tab_label():      # which tab is being renamed: "T1"
    r = subprocess.run(["tmux", "display", "-p", "-t", TARGET, "#{@label}"], capture_output=True, text=True)
    return r.stdout.strip() or "Tab"


def main(scr):
    curses.set_escdelay(25)
    curses.curs_set(1)
    curses.mousemask(curses.ALL_MOUSE_EVENTS)
    curses.use_default_colors()
    curses.init_pair(1, 208, -1)   # Claude orange for ✳
    curses.init_pair(2, 245, -1)   # grey help line
    name = name_sh("get", TARGET).stdout.strip()
    can_suggest = name_sh("can-suggest", TARGET).returncode == 0
    msg = HELP if can_suggest else "Enter save · Esc cancel"
    label = "Board name:" if TARGET == "board" else f"{tab_label()} name:"
    star_x = 0

    def draw():
        nonlocal star_x
        scr.erase()
        h, w = scr.getmaxyx()
        field_w = max(8, w - len(label) - 9)
        shown = name[-field_w:]
        scr.addstr(1, 1, label)
        fx = len(label) + 2
        scr.addstr(1, fx, "[" + shown.ljust(field_w) + "]")
        star_x = fx + field_w + 3
        if can_suggest and star_x < w - 1:
            scr.addstr(1, star_x, "✳", curses.color_pair(1) | curses.A_BOLD)
        scr.addstr(3, 1, msg[: max(0, w - 2)], curses.color_pair(2))
        scr.move(1, fx + 1 + len(shown))
        scr.refresh()

    def suggest():
        nonlocal name, msg
        msg = "✳ asking Claude…"
        draw()
        try:
            r = name_sh("suggest", TARGET, timeout=45)
        except subprocess.TimeoutExpired:
            msg = "Claude did not answer · type a name instead"
            return
        out = r.stdout.strip()
        if r.returncode == 0 and out:
            name = out
            name_sh("set", TARGET, name)
            msg = "✳ applied · edit and Enter to change it, Esc to keep"
        else:
            msg = out or "Claude did not answer · type a name instead"

    while True:
        draw()
        try:
            ch = scr.get_wch()
        except curses.error:
            continue
        if ch in ("\n", "\r", curses.KEY_ENTER):
            if name_sh("set", TARGET, name).returncode == 0:
                return
            msg = "Could not save the name · Esc to close"
        if ch == "\x1b":
            return
        if ch in (curses.KEY_BACKSPACE, "\x7f", "\b"):
            name = name[:-1]
        elif can_suggest and ch == "\t":
            suggest()
        elif can_suggest and ch == curses.KEY_MOUSE:
            try:
                _, x, y, _, _ = curses.getmouse()
            except curses.error:
                continue
            if y == 1 and star_x <= x <= star_x + 1:
                suggest()
        elif isinstance(ch, str) and ch.isprintable():
            name += ch


if __name__ == "__main__":
    curses.wrapper(main)
