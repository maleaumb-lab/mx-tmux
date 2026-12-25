#!/usr/bin/python3 -I
"""Perplexity in a tab, and as a helper for Claude and ChatGPT, on your own Perplexity subscription (no API key).

  pplx.py                                    chat (what ▷ Perplexity starts); /help lists its commands
  pplx.py ask [--effort E] [question]        one question (or on stdin): answer, sources, credits; exit 1 on failure
  pplx.py status                             is Perplexity's app installed and signed in?

Questions go through Perplexity's own command-line app (`perplexity computer exec`), signed in with your account. Its
sessions run in Perplexity's cloud: this Mac is never connected, so they see no files here and run nothing here.
They count against the plan's Computer usage and credits; what Perplexity reports is shown under every answer.
"""
import json
import os
import re
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import termios
import textwrap
import unicodedata

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, HERE)
EFFORT = re.compile(r"[a-z][a-z0-9_-]{0,20}")      # the names are Perplexity's: `/effort` lists them
INSTALLER = "https://releases.perplexity.ai/install.sh"
USAGE_PAGE = "https://www.perplexity.ai/account/usage"
G, T, B, R, N = "\x1b[38;5;245m", "\x1b[38;5;44m", "\x1b[1m", "\x1b[38;5;203m", "\x1b[0m"
LOGO = "\x1b[38;2;38;92;102m"      # quiet turquoise, behind the text like the logo of ChatGPT's start screen
HELP = """  /new             forget this conversation, start another
  /effort [LEVEL]  how hard it thinks (higher = slower, more credits); without a level: the list
  /usage           what is left of your plan
  /login           use another Perplexity account
  /quit            back to the shell (Ctrl-D too); Ctrl-C stops an answer"""


class Failed(Exception):
    """Something to tell the user in one line."""


def clean(text):
    """Text from the web, for a terminal: no escape or control characters except newline and tab."""
    return "".join(c for c in str(text) if c in "\n\t" or unicodedata.category(c)[0] != "C")


# ---- Perplexity's own app
def cli():
    """Its full path, or ''. MT_PPLX_BIN: another copy (tests)."""
    for path in (os.environ.get("MT_PPLX_BIN"), None if os.environ.get("MT_PPLX_BIN") else os.path.expanduser("~/.local/bin/perplexity")):
        if path and os.access(path, os.X_OK):
            return path
    return "" if os.environ.get("MT_PPLX_BIN") else shutil.which("perplexity") or ""


def note(text, colour=""):
    """One of our own messages, broken between words at the width of the tab."""
    wide = max(20, min(100, shutil.get_terminal_size().columns - 1))
    print("\n".join(colour + line + (N if colour else "") for line in textwrap.wrap(text, wide, initial_indent="  ", subsequent_indent="  ",
                                                                                   break_on_hyphens=False)))


def account():
    """-> (signed in?, may use it?, plan, email). Raises Failed when Perplexity cannot tell."""
    try:
        r = subprocess.run([cli(), "--json", "account", "status"], capture_output=True, text=True, timeout=40, stdin=subprocess.DEVNULL)
        a = json.loads(r.stdout)
        caps = a.get("capabilities") or {}
        allowed = (caps.get("computer") or {}).get("allowed")
        plan = caps.get("plan")
        plan = plan.get("tier") if isinstance(plan, dict) else plan
        return bool(a.get("signed_in")), allowed is not False, one_line(plan, 30) if isinstance(plan, str) else "", one_line(a.get("email"), 100)
    except subprocess.TimeoutExpired:
        raise Failed("Perplexity did not answer; try again in a minute")
    except (OSError, ValueError, AttributeError):
        raise Failed("Perplexity's app did not say whether you are signed in; run `perplexity doctor` in a terminal")


def install():
    note("This uses your Perplexity subscription (Pro, Max or Enterprise), no API key.")
    note("It needs Perplexity's own command-line app: about 80 MB, in ~/.local. Nothing starts in the background.")
    print()
    input(f"  {B}Enter{N} = install it now   ·   Ctrl-C = not now ")
    with tempfile.TemporaryDirectory() as d:
        script = os.path.join(d, "install.sh")
        if subprocess.run(["/usr/bin/curl", "--proto", "=https", "-fsSL", "--max-time", "60", INSTALLER, "-o", script]).returncode:
            raise Failed("the installer could not be downloaded")
        if subprocess.run(["/bin/sh", script, "--no-modify-path"]).returncode or not cli():
            raise Failed("the installation did not finish")


def login():
    print()
    note("Sign in in the browser window that opens. Only your account: this Mac is not connected to it.")
    print()
    # --account-only: without it Perplexity could also run commands on this Mac
    if subprocess.run([cli(), "login", "--account-only"]).returncode:
        raise Failed("the sign-in did not finish")


def switch(email=""):
    """Another account. The app signs in whichever account the browser is using, so that one comes first."""
    print()
    note(f"To use another account{' than ' + email if email else ''}:")
    note("1. In your browser, open perplexity.ai, sign out, and sign in to the right account (Apple, Google or email).")
    note("2. Come back here and press Enter.")
    input(f"\n  {B}Enter{N} = continue   ·   Ctrl-C = not now ")
    subprocess.run([cli(), "logout", "--account-only"], stdin=subprocess.DEVNULL, capture_output=True)    # signed in, login does nothing
    login()


def set_up():
    """Installed, signed in and allowed -> the plan's name. Asks the user where needed."""
    if not cli():
        install()
    signed, allowed, plan, email = account()
    if not signed:
        login()
        signed, allowed, plan, email = account()
    while signed and not allowed:
        print()
        note(f"{email or 'This account'} has no Perplexity plan that includes this (Pro, Max or Enterprise).", R)
        switch(email)
        signed, allowed, plan, email = account()
    if not signed:
        raise Failed("you are not signed in")
    return plan, email


def why(code, said=""):
    return {3: "you are not signed in to Perplexity. Click ▷ Perplexity in a tab, or type /login there",
            4: "Perplexity no longer accepts this sign-in. Click ▷ Perplexity in a tab, or type /login there",
            6: "this Perplexity account may not use the command-line app: it needs Pro, Max or Enterprise",
            7: "Perplexity is busy or not reachable; try again in a few minutes",
            8: "Perplexity's app is too old: run `perplexity update` in a terminal",
            9: f"your plan's usage or credits are used up: {USAGE_PAGE}"}.get(code) or said or f"Perplexity stopped (code {code})"


def default_effort():
    r = subprocess.run([os.path.join(HERE, "settings.sh"), "get", "perplexity.effort"], capture_output=True, text=True)
    return r.stdout.strip() if EFFORT.fullmatch(r.stdout.strip()) else ""      # "" = the account's own default


# ---- one question
def one_line(text, most=200):
    return " ".join(clean(text or "").split())[:most]


def wanted(ev):
    """What the session asks for, in words."""
    out = [one_line(ev.get("title"))]
    for q in ev.get("questions") or []:
        choices = " / ".join(one_line(o.get("label"), 60) for o in q.get("options") or [])
        out.append(one_line(q.get("prompt"), 400) + (f" ({choices})" if choices else ""))
    return "\n".join(dict.fromkeys(x for x in out if x))


def ask(question, effort, previous=None, on_text=None, on_step=None):
    """-> {text, sources, files, credits, total, id, url, asks}. Raises Failed. Nothing is retried: every session counts."""
    exe = cli()
    if not exe:
        raise Failed("Perplexity is not set up yet: click ▷ Perplexity in a tab")
    # cloud: nothing runs on this Mac. deny: what would need the owner's approval is declined, never granted from here
    cmd = [exe, "computer", "exec", "--json", "--usage", "--on-interaction", "deny", "--no-save-assets"]
    if previous:
        cmd.append("--resume=" + previous)
    else:
        cmd += ["--device", "cloud", "--no-project"] + (["--effort", effort] if effort else [])
    out = {"id": previous, "url": "", "credits": None, "total": None, "asks": "", "sources": [], "files": []}
    texts, shown, ended, error, waiting = {}, {}, "", None, ""

    def show(key, text, final):
        """Prints what is new. An answer that was rewritten is printed again, once, when it is final."""
        before = shown.get(key)
        if before is None:
            bit = ("\n\n" if any(shown.values()) else "") + text
        elif text.startswith(before):
            bit = text[len(before):]
        elif final:
            bit = "\n\n" + text
        else:
            return
        shown[key] = text
        if on_text and bit:
            on_text(bit)

    with tempfile.TemporaryFile("w+", errors="replace") as notes:
        try:
            proc = subprocess.Popen(cmd + ["-"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=notes, text=True, errors="replace",
                                    cwd=tempfile.gettempdir())
        except OSError as e:
            raise Failed(f"Perplexity's app does not start: {e.strerror}")
        try:
            try:
                proc.stdin.write(question)
                proc.stdin.close()
            except BrokenPipeError:
                pass
            for line in proc.stdout:
                try:
                    ev = json.loads(line)
                    kind, item = ev.get("type"), ev.get("item") or {}
                except (ValueError, AttributeError):
                    continue
                if kind == "session.started":
                    out["id"], out["url"] = ev.get("thread_id") or previous, one_line(ev.get("web_url"), 500)
                elif kind in ("item.started", "item.updated", "item.completed"):
                    what, key, final = item.get("kind"), item.get("id"), kind == "item.completed"
                    if what == "answer_markdown":
                        texts[key] = clean(item.get("markdown") or "")
                        show(key, texts[key], final)
                    elif what == "sources" and final:
                        out["sources"] += [(str(s.get("number")), one_line(s.get("title") or s.get("host"), 100), "".join(clean(s["url"]).split()))
                                           for s in item.get("sources") or [] if s.get("url")]
                    elif what == "step" and kind == "item.started" and on_step and item.get("title"):
                        on_step(one_line(item["title"]))
                    elif what == "artifact" and final:
                        out["files"].append(one_line(item.get("title") or item.get("label"), 100))
                elif kind == "interaction.requested":
                    waiting = wanted(ev)
                elif kind == "interaction.resolved":
                    waiting = ""
                elif kind == "turn.awaiting_reply":
                    waiting = waiting or "see the question above"
                elif kind == "turn.usage":
                    out["credits"], out["total"] = ev.get("turn_credits"), ev.get("credits")
                elif kind in ("turn.completed", "turn.failed", "turn.cancelled"):
                    ended, error = kind, ev.get("error") or error
                elif kind == "error":
                    error = {"code": ev.get("code"), "message": ev.get("error")}
            rc = proc.wait()
        finally:
            if proc.poll() is None:      # stopped by the user or the board: Ctrl-C reached the app too; it stops the session, then ends
                try:
                    proc.wait(6 if sys.exc_info()[0] is KeyboardInterrupt else 0.2)
                except (subprocess.TimeoutExpired, KeyboardInterrupt):
                    proc.terminate()
                    try:
                        proc.wait(6)
                    except (subprocess.TimeoutExpired, KeyboardInterrupt):
                        proc.kill()
        notes.seek(0)
        said = [one_line(x, 300) for x in notes.read().splitlines() if x.strip()]
    out["text"] = "\n\n".join(t.strip() for t in texts.values() if t.strip())
    where = f"\n{out['url']}" if out["url"] else ""
    if rc == 5 and (waiting or out["text"]):
        out["asks"] = waiting or "see the question above"
        return out
    if rc or ended != "turn.completed":
        message = one_line((error or {}).get("message"), 300) if isinstance(error, dict) else ""
        if not rc:
            message = message or "the connection ended before the answer was complete"
        raise Failed(why(rc, message or (said[-1] if said else "")) + where)
    if not out["text"] and not out["files"]:
        raise Failed("Perplexity returned an empty answer" + where)
    return out


def number(x):
    return isinstance(x, (int, float)) and not isinstance(x, bool)


def footer(a):
    out = []
    if a["files"]:
        out += ["Made by Perplexity (open the session to get them):"] + ["  " + f for f in a["files"]]
    if a["sources"]:
        cited = set(re.findall(r"\d+", " ".join(re.findall(r"\[((?:web:)?\d+(?:\s*,\s*(?:web:)?\d+)*)\]", a["text"]))))
        used = [s for s in a["sources"] if s[0] in cited] or a["sources"][:8]
        out.append("Sources:")
        out += [f"[{n}] {title}\n    {url}" for n, title, url in dict.fromkeys(used)]
    if a["url"]:
        out.append("Session: " + a["url"])
    use = f"{a['credits']:g} credits" if number(a["credits"]) else "usage not reported"
    if number(a["credits"]) and number(a["total"]) and a["total"] > a["credits"]:
        use += f" ({a['total']:g} in this conversation)"
    return out, "Perplexity subscription · " + use


def cmd_ask(argv):
    effort, words = "", []
    while argv:
        a = argv.pop(0)
        if a == "--effort" and argv:
            effort = argv.pop(0)
        elif a == "--":
            words += argv
            break
        else:
            words.append(a)
    effort = effort or default_effort()
    if effort and not EFFORT.fullmatch(effort):
        raise Failed("--effort is one word, a level of `perplexity computer models --efforts`")
    question = " ".join(words).strip()
    if question in ("", "-"):
        question = sys.stdin.read().strip()
    if not question:
        raise Failed("empty question")
    a = ask(question, effort)
    lines, use = footer(a)
    print("\n".join([a["text"], ""] + lines + ["", use]))
    if a["asks"]:
        raise Failed("no full answer: it asks something first: " + a["asks"])


# ---- the chat tab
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


def read_question():
    """One question. Pasted lines arrive together and stay one question (each one uses the plan)."""
    lines = [input("\x01" + T + B + "\x02◈ \x01" + N + "\x02")]
    while more_typed():
        try:
            lines.append(input())
        except EOFError:
            break
    return clean("\n".join(lines)).strip()


def logo():
    """The Perplexity logo in dots, centred: the biggest that leaves room for the first question. Nothing in a small tab."""
    try:
        size = os.get_terminal_size()
        with open(os.path.join(HERE, "app", "logos", "pplx_logo.txt"), encoding="utf-8") as f:
            sizes = [a.split("\n") for a in f.read().rstrip("\n").split("\n\n")]
    except (OSError, ValueError):
        return ""
    for rows in sizes:
        wide = max(len(r) for r in rows)
        if size.lines >= len(rows) + 10 and size.columns >= wide + 4:
            above = min(4, (size.lines - len(rows) - 8) // 2)
            pad = " " * ((size.columns - wide) // 2)
            return "\n" * above + "\n".join(pad + LOGO + r + N for r in rows) + "\n" * above
    return ""


def chat():
    try:
        import readline  # noqa: F401  (arrow keys and history in input())
    except ImportError:
        pass
    signal.signal(signal.SIGINT, signal.default_int_handler)
    board, effort, previous, total = Board(), default_effort(), None, 0.0
    print(f"\n {T}{B}◈ Perplexity{N}  answers from the web, with sources  {G}/help{N}\n")
    print("\x1b[?7l" + logo() + "\x1b[?7h")      # no line wrap: a tab that is just being resized must not break it
    board.state("ready")
    try:
        plan, email = set_up()
    except Failed as e:
        print()
        note(str(e), R)
        note("Click ▷ Perplexity to try again.")
        print()
        return
    except (EOFError, KeyboardInterrupt):
        print("\n")
        return
    note(f"Your {plan + ' ' if plan else ''}subscription{' (' + email + ')' if email else ''} · questions run in Perplexity's cloud, not on this Mac", G)
    print()
    while True:
        try:
            q = read_question()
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
            arg = arg.strip()
            if word in ("/quit", "/exit"):
                return
            if word == "/new":
                previous = None
                print(f"  {G}New conversation.{N}")
            elif word == "/effort" and EFFORT.fullmatch(arg):
                effort, previous = arg, None      # a session keeps the effort it started with
                print(f"  {G}Effort {effort}, from a new conversation on.{N}")
            elif word in ("/effort", "/usage"):
                r = subprocess.run([cli(), "computer"] + (["usage"] if word == "/usage" else ["models", "--efforts"]), capture_output=True,
                                   text=True, stdin=subprocess.DEVNULL)
                print(clean(r.stdout if r.returncode == 0 else "  " + why(r.returncode, one_line(r.stderr))).rstrip() + "\n")
            elif word == "/login":
                try:
                    plan, email = (switch(), set_up())[1]
                    previous = None
                    note(f"Now using {email or 'the other account'}.", G)
                except Failed as e:
                    print(f"  {R}{e}{N}")
                except (EOFError, KeyboardInterrupt):
                    print()
            else:
                print(HELP)
            board.state("ready")
            continue
        board.state("working")
        print(f"  {G}… searching (Ctrl-C stops){N}", flush=True)
        begun = []

        def on_text(bit):
            if not begun:
                begun.append(1)
                print()
            print(bit, end="", flush=True)

        def on_step(title):
            print(("\n" if begun else "") + f"  {G}· {title}{N}", flush=True)
        try:
            a = ask(q, effort, previous, on_text, on_step)
        except KeyboardInterrupt:
            print(f"\n  {G}Stopped.{N}\n")
            board.state("ready")
            continue
        except Failed as e:
            print(f"\n  {R}{e}{N}\n")
            board.state("input", "question", "question", str(e))
            continue
        previous = a["id"] or previous
        total += a["credits"] if number(a["credits"]) else 0
        lines, use = footer(a)
        print("\n" + ("\n" + G + "\n".join(lines) + N + "\n" if lines else "") + f"\n{G}{use}{N}\n")
        board.credits(total)
        if a["asks"]:
            print(f"  {B}Perplexity asks:{N} {a['asks']}\n  {G}Type your answer, or finish it on the session's page.{N}\n")
            board.state("input", "question", "question", one_line(a["asks"]))
            continue
        try:
            import mt_last
            summary = mt_last.last_line(a["text"])
        except Exception:
            summary = a["text"][:200]
        board.state("review", "answer", "answer", summary)


def main():
    argv = sys.argv[1:]
    for sig in (signal.SIGTERM, signal.SIGHUP):      # a stopped helper or a closed tab must stop its session too (ask's finally)
        signal.signal(sig, lambda n, _: sys.exit(128 + n))
    try:
        if not argv or argv == ["chat"]:
            chat()
        elif argv[0] == "ask":
            cmd_ask(argv[1:])
        elif argv == ["status"]:
            if not cli():
                raise Failed("Perplexity's app is not installed: click ▷ Perplexity in a tab")
            signed, allowed, plan, _ = account()
            if not signed or not allowed:
                raise Failed(why(3 if not signed else 6))
            print("signed in to Perplexity" + (f" ({plan})" if plan else ""))
        else:
            print(__doc__)
            sys.exit(2)
    except Failed as e:
        print(f"perplexity: {e}")
        sys.exit(1)
    except KeyboardInterrupt:
        sys.exit(130)


if __name__ == "__main__":
    main()
