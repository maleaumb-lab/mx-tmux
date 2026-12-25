"""What the chat tabs share (pplx.py, gemini.py): the start screen, reading a question, the board's states, the conversation loop."""
import json
import os
import select
import shutil
import signal
import subprocess
import sys
import termios
import textwrap
import unicodedata

HERE = os.path.dirname(os.path.realpath(__file__))
G, B, R, N = "\x1b[38;5;245m", "\x1b[1m", "\x1b[38;5;203m", "\x1b[0m"


class Failed(Exception):
    """Something to tell the user in one line. code = the exit code of the app behind it, when that says why."""

    def __init__(self, text, code=0):
        super().__init__(text)
        self.code = code


def clean(text):
    """Text from the web, for a terminal: no escape or control characters except newline and tab."""
    return "".join(c for c in str(text) if c in "\n\t" or unicodedata.category(c)[0] != "C")


def one_line(text, most=200):
    return " ".join(clean(text or "").split())[:most]


def note(text, colour=""):
    """One of our own messages, broken between words at the width of the tab."""
    wide = max(20, min(100, shutil.get_terminal_size().columns - 1))
    print("\n".join(colour + line + (N if colour else "") for line in textwrap.wrap(text, wide, initial_indent="  ", subsequent_indent="  ",
                                                                                   break_on_hyphens=False)))


def number(x):
    return isinstance(x, (int, float)) and not isinstance(x, bool)


def setting(key):
    r = subprocess.run([os.path.join(HERE, "settings.sh"), "get", key], capture_output=True, text=True)
    return r.stdout.strip()


def end_quietly():
    """A stopped helper or a closed tab must also stop what it started (the finally of stream())."""
    for sig in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, lambda n, _: sys.exit(128 + n))


def finish(proc):
    """After a question: nothing keeps running. Ctrl-C reached the app too; it gets a moment to end by itself."""
    if proc.poll() is None:
        try:
            proc.wait(6 if sys.exc_info()[0] is KeyboardInterrupt else 0.2)
        except (subprocess.TimeoutExpired, KeyboardInterrupt):
            proc.terminate()
            try:
                proc.wait(6)
            except (subprocess.TimeoutExpired, KeyboardInterrupt):
                proc.kill()


class Board:
    """Tells the board what this tab is doing. Silent when the chat was not started by ▷."""

    def __init__(self):
        self.pane, launch = os.environ.get("TMUX_PANE"), os.environ.get("MT_LLM_RUN")
        if self.pane and launch:
            r = subprocess.run(["tmux", "show", "-p", "-v", "-t", self.pane, "@llm_run"], capture_output=True, text=True)
            if r.stdout.strip() != launch:
                self.pane = None
        else:
            self.pane = None

    def state(self, state, note="", kind="", text=""):
        if not self.pane:
            return
        try:
            import mt_last
            import mt_state
            if text:
                mt_last.put(self.pane, kind, text)
            mt_state.put(self.pane, state, note)
        except Exception:      # an update in progress must not cost the user an answer
            pass

    def credits(self, total):
        if not self.pane:
            return
        try:
            import mt_state
            path = mt_state.state_path(self.pane) + ".status.json"
            with open(path + ".tmp", "w") as f:
                json.dump({"credits": round(total, 2)}, f)
            os.replace(path + ".tmp", path)
        except Exception:
            pass


def more_typed():
    """Is more text already waiting? A terminal in line mode hides a last line that has no Enter yet, so look without line mode."""
    if not sys.stdin.isatty():
        return False
    fd = sys.stdin.fileno()
    old = termios.tcgetattr(fd)
    new = termios.tcgetattr(fd)
    new[3] &= ~(termios.ICANON | termios.ECHO)
    try:
        termios.tcsetattr(fd, termios.TCSANOW, new)
        return bool(select.select([fd], [], [], 0.08)[0])
    finally:
        termios.tcsetattr(fd, termios.TCSANOW, old)


def read_question(prompt):
    """One question. Pasted lines arrive together and stay one question (each one uses the plan)."""
    lines = [input(prompt)]
    while more_typed():
        try:
            lines.append(input())
        except EOFError:
            break
    return clean("\n".join(lines)).strip()


def logo(name, paint):
    """app/logos/<name>_logo.txt, centred: the biggest that leaves room for the first question. Nothing in a small tab.
    paint(x, y) = the colour at 0..1 across and down, as "r;g;b"."""
    try:
        size = os.get_terminal_size()
        with open(os.path.join(HERE, "app", "logos", name + "_logo.txt"), encoding="utf-8") as f:
            sizes = [a.split("\n") for a in f.read().rstrip("\n").split("\n\n")]
    except (OSError, ValueError):
        return ""
    for rows in sizes:
        wide = max(len(r) for r in rows)
        if size.lines >= len(rows) + 10 and size.columns >= wide + 4:
            above = min(4, (size.lines - len(rows) - 8) // 2)
            pad, out = " " * ((size.columns - wide) // 2), []
            for y, row in enumerate(rows):
                line, last = pad, None
                for x, c in enumerate(row):
                    colour = paint(x / wide, y / len(rows))
                    if colour != last and c != " ":
                        line, last = line + f"\x1b[38;2;{colour}m", colour
                    line += c
                out.append(line + N)
            return "\n" * above + "\n".join(out) + "\n" * above
    return ""


def chat(app):
    """app: name, prompt, help, screen(), set_up(), ask(question, board, on_text, on_step) -> {text, lines, use, credits?, asks?},
    command(word, arg) -> False when it is not one of its own."""
    try:
        import readline  # noqa: F401  (arrow keys and history in input())
    except ImportError:
        pass
    signal.signal(signal.SIGINT, signal.default_int_handler)
    board, total = Board(), 0.0
    app.screen()
    board.state("ready")
    try:
        app.set_up()
    except Failed as e:
        print()
        note(str(e), R)
        note(f"Click ▷ {app.name} to try again.")
        print()
        return
    except (EOFError, KeyboardInterrupt):
        print("\n")
        return
    while True:
        try:
            q = read_question(app.prompt)
        except EOFError:
            print()
            return
        except KeyboardInterrupt:
            print()
            continue
        if not q:
            continue
        if q.startswith("/") and "\n" not in q:
            word, _, arg = q.partition(" ")
            if word in ("/quit", "/exit"):
                return
            try:
                if not app.command(word, arg.strip()):
                    print(app.help)
            except Failed as e:
                note(str(e), R)
            except (EOFError, KeyboardInterrupt):
                print()
            board.state("ready")
            continue
        board.state("working")
        begun = []

        def on_text(bit):
            if not begun:
                begun.append(1)
                print()
            print(bit, end="", flush=True)

        def on_step(title):
            print(("\n" if begun else "") + f"  {G}· {title}{N}", flush=True)
        try:
            a = app.ask(q, board, on_text, on_step)
        except (EOFError, KeyboardInterrupt):
            print(f"\n  {G}Stopped.{N}\n")
            board.state("ready")
            continue
        except Failed as e:
            print()
            for line in str(e).split("\n"):
                note(line, R)
            print()
            board.state("input", "question", "question", str(e))
            continue
        print("\n" + ("\n" + G + "\n".join(a["lines"]) + N + "\n" if a["lines"] else "") + f"\n{G}{a['use']}{N}\n")
        if number(a.get("credits")):
            total += a["credits"]
            board.credits(total)
        if a.get("asks"):
            print(f"  {B}{app.name} asks:{N} {a['asks']}\n  {G}Type your answer, or finish it on the session's page.{N}\n")
            board.state("input", "question", "question", one_line(a["asks"]))
            continue
        try:
            import mt_last
            summary = mt_last.last_line(a["text"])
        except Exception:
            summary = a["text"][:200]
        board.state("review", "answer", "answer", summary)


def words(argv, *flags):
    """`ask` on a command line -> ({flag: value}, question); the question may be on stdin."""
    got, rest = {f: "" for f in flags}, []
    while argv:
        a = argv.pop(0)
        if a in got and argv:
            got[a] = argv.pop(0)
        elif a == "--":
            rest += argv
            break
        else:
            rest.append(a)
    question = " ".join(rest).strip()
    if question in ("", "-"):
        question = sys.stdin.read().strip()
    if not question:
        raise Failed("empty question")
    return got, question


def main(name, doc, commands):
    """commands: {first word or "": function(arguments)}"""
    argv = sys.argv[1:]
    end_quietly()
    run = commands.get(argv[0] if argv else "")
    if not run:
        print(doc)
        sys.exit(2)
    try:
        run(argv[1:])
    except Failed as e:
        print(f"{name}: {e}")
        sys.exit(1)
    except (EOFError, KeyboardInterrupt):
        sys.exit(130)
