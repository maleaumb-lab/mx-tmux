#!/usr/bin/python3 -I
"""Antigravity (Google's Gemini models) in a tab, and as a helper for Claude and ChatGPT, on your own Google account (no API key).

  gemini.py                                  chat (what ▷ Antigravity starts); /help lists its commands
  gemini.py ask [--effort E] [--model M] [question]   one question (or on stdin); exit 1 on failure
  gemini.py status                           is Google's app installed and signed in?

Questions go through Google's own app `agy` (Antigravity CLI) in its headless mode, which its terms allow. `agy` can work on this
Mac, so every question here runs with commands, files and connected tools denied (LOCKED), in an empty folder: it can search and read the web,
nothing else. /open starts Google's full app instead, with its own approvals.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import webchat  # noqa: E402
from webchat import B, G, N, Failed, clean, finish, note, one_line  # noqa: E402

NAME = one_line(os.environ.get("MT_GEMINI_NAME"), 20) or "Antigravity"      # what the tab calls itself (films say Gemini)
WORD = re.compile(r"[a-z0-9][a-z0-9._-]{0,60}")
INSTALLER = "https://antigravity.google/cli/install.sh"
STOPS = ((71, 150, 228), (132, 122, 206), (195, 103, 127))      # the blue, violet and rose of Gemini CLI's title
LOCKED = {"permissions": {"allow": ["read_url(*)"],
                          "deny": ["command(*)", "write_file(*)", "read_file(*)", "execute_url(*)", "download_url(*)", "mcp(*)"]},
          "useG1Credits": False}      # and never paid credits


def colour(t):
    t = max(0.0, min(1.0, t)) * (len(STOPS) - 1)
    i = min(int(t), len(STOPS) - 2)
    return ";".join(str(round(a + (b - a) * (t - i))) for a, b in zip(STOPS[i], STOPS[i + 1]))


def shade(text):
    return "".join(f"\x1b[38;2;{colour(i / max(1, len(text) - 1))}m{c}" for i, c in enumerate(text)) + N


# ---- Google's app
def cli():
    """Its full path, or ''. MT_GEMINI_BIN: another copy (tests)."""
    other = os.environ.get("MT_GEMINI_BIN")
    path = other or os.path.expanduser("~/.local/bin/agy")
    if os.access(path, os.X_OK):
        return path
    return "" if other else shutil.which("agy") or ""


def folder():
    """An empty folder of its own: agy reads instructions and settings from the folder it starts in."""
    d = os.path.join(os.path.realpath(os.environ.get("MT_STATE") or os.path.expanduser("~/.config/tmux-board/state")), "gemini")
    os.makedirs(d, exist_ok=True)
    return d


def signed_in():
    try:
        return subprocess.run([cli(), "login", "--status"], capture_output=True, timeout=40, stdin=subprocess.DEVNULL).returncode == 0
    except subprocess.TimeoutExpired:
        raise Failed("Google did not answer; try again in a minute")


def install():
    note("Antigravity is Google's own app for its Gemini models. It signs in with your Google account, no API key.")
    note("It is not on this Mac yet. It goes to ~/.local/bin and may add that folder to the PATH in your shell settings.")
    input(f"\n  {B}Enter{N} = install it now   ·   Ctrl-C = not now ")
    with tempfile.TemporaryDirectory() as d:
        script = os.environ.get("MT_GEMINI_INSTALLER") or os.path.join(d, "install.sh")
        if not os.environ.get("MT_GEMINI_INSTALLER") and subprocess.run(
                ["/usr/bin/curl", "--proto", "=https", "-fsSL", "--max-time", "60", INSTALLER, "-o", script]).returncode:
            raise Failed("the installer could not be downloaded")
        if subprocess.run(["/bin/bash", script]).returncode or not cli():
            raise Failed("the installation did not finish")


def login():
    print()
    note("Sign in with your Google account in the browser window that opens.")
    print()
    if subprocess.run([cli(), "login"]).returncode or not signed_in():
        raise Failed("the sign-in did not finish")


def ask(question, effort="", model="", previous="", on_text=None, on_step=None):
    """-> {text, id, denied}. Raises Failed."""
    exe = cli()
    if not exe:
        raise Failed("Antigravity is not set up yet: click ▷ Antigravity in a tab")
    # the question goes on stdin: arguments are visible to every program on the Mac
    cmd = [exe, "--input-format", "stream-json", "--output-format", "stream-json", "--no-server", "--sandbox", "--disable-slash-commands",
           "--settings", json.dumps(LOCKED)]
    for flag, value in (("--effort", effort), ("--model", model), ("--conversation", previous)):
        cmd += [flag, value] if value else []
    result, parts, seen, denied, started = None, {}, set(), [], previous
    with tempfile.TemporaryFile("w+", errors="replace") as notes:
        try:
            proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=notes, text=True, errors="replace", cwd=folder())
        except OSError as e:
            raise Failed(f"Google's app does not start: {e.strerror}")
        try:
            try:
                proc.stdin.write(json.dumps({"event": "user", "message": {"content": question}}) + "\n")
                proc.stdin.close()
            except BrokenPipeError:
                pass
            for line in proc.stdout:
                try:
                    ev = json.loads(line)
                    kind = ev.get("event")
                except (ValueError, AttributeError):
                    continue
                started = ev.get("conversation_id") or started
                step = ev.get("step_update") or {}
                if step.get("step_type") == "agent_response" and step.get("text_delta"):
                    n, bit = step.get("step_index"), clean(step["text_delta"])
                    if on_text:
                        on_text(("\n\n" if parts and n not in parts else "") + bit)
                    parts[n] = parts.get(n, "") + bit
                elif step.get("step_type") == "tool" and step.get("step_index") not in seen:
                    seen.add(step.get("step_index"))
                    info = step.get("tool_info") or {}
                    given = info.get("parameters") if isinstance(info.get("parameters"), dict) else {}
                    what = next((str(v) for k, v in given.items() if re.search("query|url", k, re.I) and v), "")
                    if on_step:
                        on_step(one_line(f"{(step.get('tool_name') or info.get('name') or 'tool').replace('_', ' ')} {what}", 160))
                elif kind == "result":
                    result = ev.get("result") or {}
            rc = proc.wait()
        finally:
            finish(proc)
        notes.seek(0)
        said = [one_line(x, 300) for x in notes.read().splitlines() if x.strip()]
    result = result or {}
    if rc or result.get("status") != "SUCCESS":
        why = one_line(result.get("error"), 300) or (said[-1] if said else "the connection ended before the answer was complete")
        if re.search("not signed in|authenticat", why, re.I):
            why = "you are not signed in to Google. Click ▷ Antigravity in a tab, or type /login there"
        elif re.search("quota|rate limit|exhausted", why, re.I):
            why = f"your Google plan's allowance is used up for now ({why})"
        raise Failed(why)
    text = "\n\n".join(p.strip() for p in parts.values() if p.strip()) or clean(result.get("response") or "").strip()
    if not text:
        raise Failed("Antigravity returned an empty answer")
    if not parts and on_text:
        on_text(text)
    denied = [s for s in said if re.search("denied|permission", s, re.I)]
    return {"text": text, "id": result.get("conversation_id") or started, "denied": bool(denied)}


class Tab:
    name = NAME
    prompt = "\x01\x1b[38;2;" + colour(0) + "m" + B + "\x02✦ \x01" + N + "\x02"
    help = """  /new             forget this conversation, start another
  /model [NAME]    another model; without a name: the list
  /effort LEVEL    low, medium, high, xhigh or max (higher = slower, uses more of your allowance)
  /usage           what is left of your Google plan
  /open            Google's full app, which can also work on files (it asks first)
  /login           use another Google account
  /quit            back to the shell (Ctrl-D too); Ctrl-C stops an answer"""

    def __init__(self):
        self.previous, self.model, self.effort = "", webchat.setting("gemini.model"), webchat.setting("gemini.effort")
        self.model, self.effort = (x if WORD.fullmatch(x) else "" for x in (self.model, self.effort))

    def screen(self):
        print(f"\n {shade('✦ ' + NAME)}  {G}Google's AI, on your account · /help{N}\n")
        art = webchat.logo("gemini", lambda x, y: colour(0.7 * x + 0.3 * y))
        wide = shutil.get_terminal_size().columns
        hello = " " * max(0, (wide - 5) // 2) + B + shade("Hello") + "\n" + " " * max(0, (wide - 25) // 2) + G + "How can I help you today?" + N + "\n"
        print("\x1b[?7l" + art.rstrip("\n") + ("\n\n" + hello if art else "") + "\x1b[?7h")

    def set_up(self):
        if not cli():
            install()
        if not signed_in():
            login()

    def command(self, word, arg):
        if word == "/new":
            self.previous = ""
            print(f"  {G}New conversation.{N}")
        elif word == "/effort" and arg in ("low", "medium", "high", "xhigh", "max"):
            self.effort = arg
            print(f"  {G}Effort {arg}.{N}")
        elif word == "/model" and WORD.fullmatch(arg):
            self.model = arg
            print(f"  {G}Model {arg}.{N}")
        elif word in ("/model", "/usage"):
            r = subprocess.run([cli(), "models" if word == "/model" else "usage"], capture_output=True, text=True, stdin=subprocess.DEVNULL)
            print(clean(r.stdout or r.stderr).rstrip() + "\n")
        elif word == "/login":
            subprocess.run([cli(), "logout"], stdin=subprocess.DEVNULL, capture_output=True)
            self.previous = ""
            login()
        elif word == "/open":
            subprocess.run([cli()] + (["--conversation", self.previous] if self.previous else []))
        else:
            return False
        return True

    def ask(self, question, board, on_text, on_step):
        print(f"  {G}… thinking (Ctrl-C stops){N}", flush=True)
        a = ask(question, self.effort, self.model, self.previous, on_text, on_step)
        self.previous = a["id"] or self.previous
        lines = ["It wanted to use something on this Mac, which is switched off here. /open starts Google's full app."] if a["denied"] else []
        return {"text": a["text"], "lines": lines, "use": NAME + " · your Google account"}


def cmd_ask(argv):
    got, question = webchat.words(argv, "--effort", "--model")
    for flag, value in got.items():
        if value and not WORD.fullmatch(value):
            raise Failed(f"{flag} is one word")
    a = ask(question, got["--effort"] or webchat.setting("gemini.effort"), got["--model"] or webchat.setting("gemini.model"))
    print(a["text"] + "\n\nAntigravity · the user's Google account")


def cmd_status(_):
    if not cli():
        raise Failed("Google's app is not installed: click ▷ Antigravity in a tab")
    if not signed_in():
        raise Failed("not signed in to Google: click ▷ Antigravity in a tab")
    print("signed in to Google")


if __name__ == "__main__":
    webchat.main("gemini", __doc__, {"": lambda _: webchat.chat(Tab()), "chat": lambda _: webchat.chat(Tab()), "ask": cmd_ask, "status": cmd_status})
