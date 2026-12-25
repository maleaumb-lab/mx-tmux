#!/usr/bin/python3 -I
"""Grok (xAI) in a tab, and as a helper for Claude and ChatGPT, on your own Grok account (no API key).

  grok.py                                    chat (what ▷ Grok starts); /help lists its commands
  grok.py ask [--effort E] [--model M] [question]   one question (or on stdin); exit 1 on failure
  grok.py status                             is xAI's app installed and signed in?

Questions go through xAI's own app `grok` (Grok Build) in its headless mode. `grok` can work on this Mac, and by itself it also reads
Claude's and Cursor's rules, starts their connected tools and runs their hooks. So every question here gets the web and X search tools
only (LOCKED), none of those settings (ALONE), and an empty folder. /open starts xAI's full app instead, with its own approvals.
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

NAME = "Grok"
WORD = re.compile(r"[a-z0-9][a-z0-9._-]{0,60}")
EFFORTS = ("none", "minimal", "low", "medium", "high", "xhigh", "max")
INSTALLER = "https://x.ai/cli/unified/install.sh"
LIGHT, DARK = 250, 105      # white to grey, as the logo on grok.com
# The plan covers xAI's own models; any other one is paid from extra credit from the first question
OWN = ("*grok*", "*composer*")
RULES = ("You are Grok, answering questions in a small chat window of a terminal. Search the web, and X when posts matter, for anything "
         "recent or uncertain, and give the links you used. You cannot see files or run commands on this computer: when the user needs "
         "that, say that /open starts the full Grok app. Write plain text that reads well in a terminal: short paragraphs and simple lists.")
LOCKED = ["--tools", "web_search,web_fetch,XSearch", "--disallowed-tools", "CallMcpTool,GetMcpTools,ListMcpResources,FetchMcpResource",
          "--no-subagents", "--no-plan", "--no-memory", "--permission-mode", "dontAsk", "--allow", "WebFetch", "--allow", "XSearch",
          "--deny", "Bash", "--deny", "Read", "--deny", "Edit", "--deny", "Write", "--deny", "Grep", "--deny", "MCPTool"]
ALONE = {f"GROK_{who}_{what}_ENABLED": "0" for who in ("CLAUDE", "CURSOR") for what in ("SKILLS", "RULES", "AGENTS", "MCPS", "HOOKS")}


def colour(t):
    c = round(LIGHT + (DARK - LIGHT) * max(0.0, min(1.0, t)))
    return f"{c};{c};{c}"


def shade(text):
    return "".join(f"\x1b[38;2;{colour(0.7 * i / max(1, len(text) - 1))}m{c}" for i, c in enumerate(text)) + N


# ---- xAI's app
def cli():
    """Its full path, or ''. MT_GROK_BIN: another copy (tests)."""
    other = os.environ.get("MT_GROK_BIN")
    path = other or os.path.join(os.environ.get("GROK_HOME") or os.path.expanduser("~/.grok"), "bin", "grok")
    if os.access(path, os.X_OK):
        return path
    return "" if other else shutil.which("grok") or ""


def env():
    """For everything but the full app: no API key (it would be billed apart from the plan), no other server, no setting from outside."""
    e = {k: v for k, v in os.environ.items() if k == "GROK_HOME" or not k.startswith(("GROK_", "XAI_", "CURSOR_"))}
    return {**e, **ALONE, "GROK_MEMORY": "0", "GROK_SUBAGENTS": "0", "GROK_WORKFLOWS": "0", "GROK_WEB_FETCH": "1",
            "GROK_TELEMETRY_ENABLED": "0", "GROK_CONFIG": json.dumps({"models": {"allowed_models": OWN}})}


def folder():
    """An empty folder outside every project: grok reads the rules of the project it starts in, and tells xAI the folder's path."""
    d = os.path.join(os.path.realpath(tempfile.gettempdir()), f"mxtmux-grok-{os.getuid()}")
    os.makedirs(d, mode=0o700, exist_ok=True)
    if os.path.islink(d) or os.stat(d).st_uid != os.getuid():
        raise Failed(f"{d} belongs to someone else")
    return d


def run(*args):
    try:
        return subprocess.run([cli(), *args], capture_output=True, text=True, errors="replace", timeout=40, stdin=subprocess.DEVNULL,
                              env=env(), cwd=folder())
    except subprocess.TimeoutExpired:
        raise Failed("Grok did not answer; try again in a minute")
    except OSError as e:
        raise Failed(f"xAI's app does not start: {e.strerror}")


def signed_in():
    try:
        return json.loads(run("whoami", "--format", "json").stdout)["isAuthenticated"] is True
    except (ValueError, KeyError, TypeError):
        raise Failed("the `grok` on this Mac is an older or another program. If it is xAI's, this updates it: grok update --channel unified")


def install():
    note("Grok here is Grok Build, xAI's own app. It signs in with your Grok account, no API key.")
    note("It is not on this Mac yet. It takes about 700 MB in ~/.grok, puts the commands grok, agent and gork in ~/.local/bin and may add "
         "that folder to the PATH in your shell settings.")
    input(f"\n  {B}Enter{N} = install it now   ·   Ctrl-C = not now ")
    with tempfile.TemporaryDirectory() as d:
        script = os.environ.get("MT_GROK_INSTALLER") or os.path.join(d, "install.sh")
        if not os.environ.get("MT_GROK_INSTALLER") and subprocess.run(
                ["/usr/bin/curl", "--proto", "=https", "-fsSL", "--max-time", "60", INSTALLER, "-o", script]).returncode:
            raise Failed("the installer could not be downloaded")
        if subprocess.run(["/bin/bash", script], env=env()).returncode or not cli():
            raise Failed("the installation did not finish")


def login():
    print()
    note("Sign in with the account that has your plan; for SuperGrok or X Premium choose “Sign in with Grok”. A browser window opens.")
    print()
    if subprocess.run([cli(), "login"], env=env(), cwd=folder()).returncode or not signed_in():
        raise Failed("the sign-in did not finish")


def plain(why):
    """What the app said -> what to do about it."""
    if re.search("not signed in|unauthori[sz]ed|authenticat", why, re.I):
        return "you are not signed in to Grok. Click ▷ Grok in a tab, or type /login there"
    if "allowed_models" in why:
        return "that model is not part of your Grok plan: it is paid from extra credit. /model lists the ones you can use here"
    if re.search("no session found", why, re.I):
        return "this conversation is no longer on this Mac. /new starts another"
    if re.search(r"quota|rate.?limit|usage limit|increase.limits|monthly.limit|credits?\b", why, re.I):
        return f"your Grok plan's allowance is used up for now ({why})"
    return why


def ask(question, effort="", model="", previous="", on_text=None, on_step=None):
    """-> {text, id, denied}. Raises Failed."""
    exe = cli()
    if not exe:
        raise Failed("Grok is not set up yet: click ▷ Grok in a tab")
    if question.lstrip().startswith("/"):
        question = "Question: " + question      # or the app takes it as one of its own commands
    # the question goes on stdin: arguments are visible to every program on the Mac
    cmd = [exe, "--no-auto-update", "-p", "--output-format", "streaming-json", "--system-prompt-override", RULES] + LOCKED
    for flag, value in (("--effort", effort), ("--model", model), ("--resume", previous)):
        cmd += [flag, value] if value else []
    parts, seen, started, error, ended = [], set(), previous, "", ""
    with tempfile.TemporaryFile("w+", errors="replace") as notes:
        try:
            proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=notes, text=True, errors="replace",
                                    cwd=folder(), env=env())
        except OSError as e:
            raise Failed(f"xAI's app does not start: {e.strerror}")
        try:
            try:
                proc.stdin.write(question + "\n")
                proc.stdin.close()
            except BrokenPipeError:
                pass
            new = True      # the next text starts a paragraph
            for line in proc.stdout:
                try:
                    ev = json.loads(line)
                    kind = ev.get("type")
                except (ValueError, AttributeError):
                    continue
                started = ev.get("sessionId") or started
                if kind == "text" and ev.get("data"):
                    bit = ("\n\n" if new and parts else "") + clean(ev["data"])
                    new = False
                    parts.append(bit)
                    if on_text:
                        on_text(bit)
                elif kind == "tool_call" and ev.get("toolCallId") not in seen:
                    seen.add(ev.get("toolCallId"))
                    new = True
                    given = ev.get("rawInput") if isinstance(ev.get("rawInput"), dict) else {}
                    what = next((str(v) for k, v in given.items() if re.search("query|url", k, re.I) and v), "")
                    if on_step:
                        on_step(one_line(f"{str(ev.get('toolName') or ev.get('title') or 'tool').replace('_', ' ')} {what}", 160))
                elif kind == "error":
                    error = one_line(ev.get("message"), 300) or "Grok stopped with an error"
                elif kind == "end":
                    ended = ev.get("stopReason") or ""
                    error = one_line(ev.get("error"), 300)
            rc = proc.wait()
        finally:
            finish(proc)
        notes.seek(0)
        said = [one_line(x, 300) for x in notes.read().splitlines() if x.strip()]
    if error or rc or ended not in ("end_turn", "max_tokens"):
        last = next((s for s in reversed(said) if s.startswith("Error")), "")
        raise Failed(plain(error or last or "the connection ended before the answer was complete"))
    text = "".join(parts).strip()
    if not text:
        raise Failed("Grok returned an empty answer")
    return {"text": text, "id": started, "denied": any("permission required" in s for s in said)}


class Tab:
    name = NAME
    prompt = "\x01\x1b[38;2;" + colour(0) + "m" + B + "\x02⊘ \x01" + N + "\x02"
    help = """  /new             forget this conversation, start another
  /model [NAME]    another Grok model; without a name: the list
  /effort LEVEL    none, minimal, low, medium, high, xhigh or max, if the model has levels (higher = slower, uses more of your plan)
  /usage           what is left of your Grok plan
  /open            xAI's full app, which can also work on files (it asks first)
  /login           use another account
  /quit            back to the shell (Ctrl-D too); Ctrl-C stops an answer"""

    def __init__(self):
        self.previous, self.model, self.effort = "", webchat.setting("grok.model"), webchat.setting("grok.effort")
        self.model, self.effort = (x if WORD.fullmatch(x) else "" for x in (self.model, self.effort))

    def screen(self):
        print(f"\n {shade('⊘ ' + NAME)}  {G}xAI's AI, on your account · /help{N}\n")
        art = webchat.logo("grok", lambda x, y: colour(0.35 * x + 0.65 * y))
        wide = shutil.get_terminal_size().columns
        hello = "What do you want to know?"
        print("\x1b[?7l" + art.rstrip("\n") + ("\n\n" + " " * max(0, (wide - len(hello)) // 2) + B + shade(hello) + "\n" if art else "") + "\x1b[?7h")

    def set_up(self):
        if not cli():
            install()
        if not signed_in():
            login()

    def command(self, word, arg):
        if word == "/new":
            self.previous = ""
            print(f"  {G}New conversation.{N}")
        elif word == "/effort" and arg in EFFORTS:
            self.effort = arg
            print(f"  {G}Effort {arg}.{N}")
        elif word == "/model" and WORD.fullmatch(arg):
            self.model = arg
            print(f"  {G}Model {arg}.{N}")
        elif word in ("/model", "/usage"):
            r = run("models" if word == "/model" else "usage")
            if r.returncode:
                raise Failed(plain(one_line(r.stderr or r.stdout, 300) or "Grok did not say"))
            print(clean(r.stdout).rstrip() + "\n")
        elif word == "/login":
            run("logout")
            self.previous = ""
            login()
        elif word == "/open":      # its own settings and approvals, but not Claude's tools, rules and hooks
            subprocess.run([cli()] + (["--resume", self.previous] if self.previous else []), env={**os.environ, **ALONE})
        else:
            return False
        return True

    def ask(self, question, board, on_text, on_step):
        print(f"  {G}… thinking (Ctrl-C stops){N}", flush=True)
        a = ask(question, self.effort, self.model, self.previous, on_text, on_step)
        self.previous = a["id"] or self.previous
        lines = ["It wanted to use something that is switched off here. /open starts xAI's full app."] if a["denied"] else []
        return {"text": a["text"], "lines": lines, "use": NAME + " · your Grok account"}


def cmd_ask(argv):
    got, question = webchat.words(argv, "--effort", "--model")
    for flag, value in got.items():
        if value and not WORD.fullmatch(value):
            raise Failed(f"{flag} is one word")
    a = ask(question, got["--effort"] or webchat.setting("grok.effort"), got["--model"] or webchat.setting("grok.model"))
    print(a["text"] + "\n\nGrok · the user's Grok account")


def cmd_status(_):
    if not cli():
        raise Failed("xAI's app is not installed: click ▷ Grok in a tab")
    if not signed_in():
        raise Failed("not signed in to Grok: click ▷ Grok in a tab")
    print("signed in to Grok")


if __name__ == "__main__":
    webchat.main("grok", __doc__, {"": lambda _: webchat.chat(Tab()), "chat": lambda _: webchat.chat(Tab()), "ask": cmd_ask, "status": cmd_status})
