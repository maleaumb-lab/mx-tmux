#!/usr/bin/python3 -I
"""Static mock of a Claude Code or Codex screen, for preview.sh only (no login, no tokens).
mock.py claude | codex | claude-permission | codex-done [command to run afterwards]
Redraws on resize; Ctrl-C ends it."""
import os
import signal
import sys

E = "\033["
R = E + "0m"
DIM = E + "2m"
B = E + "1m"
ORANGE = E + "38;2;217;119;87m"      # Claude's accent
GREY = E + "38;5;245m"
GREEN = E + "38;5;71m"
RED = E + "38;5;167m"
CYAN = E + "38;5;80m"
ADD = E + "48;2;34;64;40m"           # diff backgrounds
DEL = E + "48;2;74;34;34m"
BAR = E + "48;5;237m"                # a user message / the composer


def seg(style, text):
    return (style, text)


def claude(kind, w, home):
    L = [
        [seg(ORANGE, " ▐▛███▜▌ "), seg(B, "  Claude Code"), seg(GREY, " v2.1.334")],
        [seg(ORANGE, "▝▜█████▛▘"), seg(GREY, "  Fable 5.2 · Claude Max")],
        [seg(ORANGE, "  ▘▘ ▝▝  "), seg(GREY, "  " + home)],
        [],
        [seg(BAR, "> give each tab the look of the model it runs" + " " * w)],
        [],
        [seg("", "⏺ "), seg("", "I'll read how the board styles a tab, then add the look.")],
        [],
        [seg(GREEN, "⏺ "), seg(B, "Read"), seg("", "(alerts.sh)")],
        [seg(GREY, "  ⎿  Read 108 lines")],
        [],
        [seg(GREEN, "⏺ "), seg(B, "Update"), seg("", "(alerts.sh)")],
        [seg(GREY, "  ⎿  Updated alerts.sh with 2 additions and 1 removal")],
        [seg(GREY, "     46 "), seg(DEL, "-    [[ $fill == true ]] && ws=\"bg=$sh\"" + " " * 8)],
        [seg(GREY, "     46 "), seg(ADD, "+    [[ $fill == true ]] && ws=\"bg=$sh\"" + " " * 8)],
        [seg(GREY, "     47 "), seg(ADD, "+    [[ -z $ws ]] && ws=$lk   # alerts win" + " " * 5)],
        [],
    ]
    if kind == "claude-permission":
        L += [
            [seg("", "⏺ "), seg(B, "Bash"), seg("", "(tests/run.sh look)")],
            [],
            [seg(GREY, "─" * w)],
            [seg(B, " Bash command")],
            [],
            [seg("", "   tests/run.sh look")],
            [seg(GREY, "   Run the new tests on the isolated server")],
            [],
            [seg("", " Do you want to proceed?")],
            [seg(CYAN, " ❯ 1. Yes")],
            [seg("", "   2. Yes, and don't ask again for tests/run.sh")],
            [seg("", "   3. No, and tell Claude what to do differently "), seg(GREY, "(esc)")],
        ]
    else:
        L += [
            [seg(ORANGE, "✻ Cogitating… "), seg(GREY, "(41s · ↓ 2.3k tokens · esc to interrupt)")],
            [],
            [seg(GREY, "─" * w)],
            [seg("", "❯ "), seg(E + "7m", " ")],
            [seg(GREY, "─" * w)],
            [seg(GREY, "  ⏵⏵ auto mode on (shift+tab to cycle)")],
        ]
    return L


def codex(kind, w, home):
    L = [
        [],
        [seg(B, "  >_ OpenAI Codex"), seg(GREY, " (v0.171.0)")],
        [seg(GREY, "     " + home)],
        [],
        [seg(BAR, "› give each tab the look of the model it runs" + " " * w)],
        [],
        [seg(GREY, "• "), seg("", "I'll check how alerts style a tab before changing it.")],
        [],
        [seg(GREY, "• "), seg(B, "Ran "), seg(CYAN, "rg -n window-style alerts.sh")],
        [seg(GREY, "  └ 56:  opt $id window-style \"$ws\"")],
        [],
        [seg(GREY, "• "), seg(B, "Edited "), seg("", "alerts.sh "), seg(GREEN, "(+2 "), seg(RED, "-1"), seg(GREEN, ")")],
        [seg(GREY, "    46 "), seg(RED, "-    [[ $fill == true ]] && ws=\"bg=$sh\"")],
        [seg(GREY, "    46 "), seg(GREEN, "+    [[ $fill == true ]] && ws=\"bg=$sh\"")],
        [seg(GREY, "    47 "), seg(GREEN, "+    [[ -z $ws ]] && ws=$lk   # alerts win")],
        [],
    ]
    if kind == "codex-done":
        L += [
            [seg(GREY, "• "), seg("", "Done. Claude tabs and ChatGPT tabs now wear their own")],
            [seg("", "  colours; alerts still win. 18 new tests pass.")],
            [],
            [seg(GREY, "─ Worked for 2m 14s " + "─" * w)],
            [],
        ]
    else:
        L += [
            [seg(GREY, "• "), seg(B, "Working "), seg(GREY, "(38s • esc to interrupt)")],
            [],
        ]
    L += [
        [seg(B, "› "), seg(GREY, "Ask Codex to do anything")],
        [],
        [seg(GREY, "  GPT-6.2-Sol medium · " + home)],
        [seg(GREY, "  ← for agents · ? for shortcuts")],
    ]
    return L


def draw(kind):
    try:
        w, h = os.get_terminal_size()
    except OSError:
        w, h = 80, 24
    home = "~/my-project"
    lines = (claude if kind.startswith("claude") else codex)(kind, w, home)
    note = [seg(DIM, " static mock · Ctrl-C = back to a shell")]
    lines = lines[-max(0, h - 2):] if h > 2 else []   # like a terminal: a short tab shows the latest lines
    lines += [[]] * (h - 1 - len(lines)) + [note]
    out = [E + "?25l" + E + "H"]
    for i, line in enumerate(lines[:h]):
        left = w
        buf = ""
        for style, text in line:
            if left <= 0:
                break
            text = text[:left]
            left -= len(text)
            buf += style + text + R
        out.append(buf + E + "K" + ("\r\n" if i < h - 1 else ""))
    sys.stdout.write("".join(out))
    sys.stdout.flush()


def main():
    kind = sys.argv[1] if len(sys.argv) > 1 else "claude"
    signal.signal(signal.SIGWINCH, lambda *_: draw(kind))
    sys.stdout.write(E + "2J")
    draw(kind)
    try:
        while True:
            signal.pause()
    except KeyboardInterrupt:
        pass
    finally:
        sys.stdout.write(E + "?25h" + E + "2J" + E + "H")
        sys.stdout.flush()
    if len(sys.argv) > 2:   # what the tab does next (preview.sh: drop the look, back to a shell)
        os.execv("/bin/zsh", ["zsh", "-c", sys.argv[2]])


if __name__ == "__main__":
    main()
