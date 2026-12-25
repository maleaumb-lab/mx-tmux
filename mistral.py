#!/usr/bin/python3 -I
"""Mistral in a tab, and as a helper for Claude and ChatGPT, on your own Mistral account and plan (no API key).

  mistral.py                                 chat (what ▷ Mistral starts); /help lists its commands
  mistral.py ask [--effort E] [--model M] [question]   one question (or on stdin); exit 1 on failure
  mistral.py status                          is Mistral's app installed and signed in?

Questions go through Mistral's own app `vibe` in its programmatic mode, made for scripts. `vibe` can work on this Mac, so every
question here is locked: only its web search and page reading are allowed, nobody can approve anything else, it starts in an empty
folder, and it runs on a settings folder of its own (state/mistral), so what ~/.vibe allows (hooks, connected tools, approved commands)
does not count here. /open starts the full app instead, with your own settings and its own approvals.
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

NAME = "Mistral"
WORD = re.compile(r"[A-Za-z0-9][A-Za-z0-9._:/-]{0,60}")
INSTALLER = "https://mistral.ai/vibe/install.sh"
PLAN_PAGE = "https://admin.mistral.ai/subscription"
FLAG = ("255;215;0", "255;175;0", "255;130;5", "250;80;15", "225;5;0")      # the five rows of the logo
LOCKED = ["--approval-policy", "ask", "--enabled-tools", "web_search", "--enabled-tools", "web_fetch", "--max-turns", "30"]
# the same lock in settings, and nothing that costs or sends more than the question
SETTINGS = {"ENABLE_AUTO_APPROVE": "false", "ENABLE_MCP": "false", "ENABLE_CONNECTORS": "false", "ENABLE_SUBAGENTS": "false",
            "ENABLE_BACKGROUND_PROCESSES": "false", "ENABLE_PR_MONITORING": "false", "ENABLE_TELEMETRY": "false",
            "ENABLE_UPDATE_CHECKS": "false", "OUTSIDE_WORKDIR": "deny", "INCLUDE_PROJECT_CONTEXT": "false",
            "INCLUDE_COMMIT_SIGNATURE": "false", "SESSION_LOGGING__GENERATE_TITLES": "false", "API_RETRY_MAX_ELAPSED_TIME": "45",
            "TOOLS__WEB_SEARCH__PERMISSION": "always", "TOOLS__WEB_FETCH__PERMISSION": "always", "TOOLS__WEB_FETCH__SOURCE": "local"}
ROLE = """You are Mistral, a helpful assistant in a chat tab of a terminal. Answer in the language of the question, in plain text or light
Markdown. Search the web when facts matter or may have changed, and give the links you used. You have no access to this computer: of the
tools you are shown, only web_search and web_fetch work, so do not try the others.
"""
SIGNED_OUT = re.compile("missing MISTRAL_API_KEY|sign-in has expired|invalid API key|unauthorized", re.I)


def shade(text):
    """Yellow to orange to red, one step per letter."""
    stops, out = [[int(n) for n in FLAG[i].split(";")] for i in (0, 2, 4)], ""
    for i, c in enumerate(text):
        t = 2 * i / max(1, len(text) - 1)
        k = min(int(t), 1)
        out += "\x1b[38;2;" + ";".join(str(round(a + (b - a) * (t - k))) for a, b in zip(stops[k], stops[k + 1])) + "m" + c
    return out + N


# ---- Mistral's app
def cli():
    """Its full path, or ''. MT_MISTRAL_BIN: another copy (tests)."""
    other = os.environ.get("MT_MISTRAL_BIN")
    path = other or os.path.expanduser("~/.local/bin/vibe")
    if os.access(path, os.X_OK):
        return path
    return "" if other else shutil.which("vibe") or ""


def home():
    """The app's settings folder for this tab. It holds no password: the app keeps the sign-in in the Mac's Keychain, for ~/.vibe too."""
    d = os.path.join(os.path.realpath(os.environ.get("MT_STATE") or os.path.expanduser("~/.config/tmux-board/state")), "mistral")
    os.makedirs(d, mode=0o700, exist_ok=True)
    chosen = os.path.join(d, "auth_mechanism.json")
    try:
        with open(chosen) as f:
            account = json.load(f).get("mechanism") == "oidc"
    except (OSError, ValueError, AttributeError):
        account = False
    if not account:      # the account only: an API key found on this Mac would be billed apart from the plan
        with open(chosen, "w") as f:
            json.dump({"version": 1, "mechanism": "oidc", "source": "explicit"}, f)
    return d


def without_key():
    """MISTRAL_API_KEY goes before the account in this mode, and is billed as API use."""
    return {k: v for k, v in os.environ.items() if k != "MISTRAL_API_KEY"}


def env(keep=True):
    """keep: save the conversation, so that the next question can follow it."""
    e = {k: v for k, v in without_key().items() if not k.startswith("VIBE_") or k == "VIBE_TOKEN_STORE"}
    e.update({"VIBE_" + k: v for k, v in SETTINGS.items()}, VIBE_HOME=home())
    if not keep:
        e["VIBE_SESSION_LOGGING__ENABLED"] = "false"
    return e


def reason(said):
    """Its own last word on what went wrong, without our knowledge of it."""
    for start in ("Error: ", "Stopped: "):
        for line in reversed(said):
            if line.startswith(start):
                return line[len(start):]
    return said[-1] if said else "the connection ended before the answer was complete"


def why(said):
    text = reason(said)
    if SIGNED_OUT.search(text):
        return "you are not signed in to Mistral. Click ▷ Mistral in a tab, or type /login there"
    if re.search("keyring|credential store", text, re.I):
        return "the Mac's Keychain did not give Mistral's app its sign-in: allow it when the Mac asks, then try again"
    if re.search("connection attempts failed|timed out|connecterror", text, re.I):
        return "Mistral is not reachable; check the connection and try again"
    if re.search("limit reached|usage limit|quota|payment required|credits", text, re.I):
        return f"your Mistral plan's allowance is used up for now ({text})"
    if re.search("session not found", text, re.I):
        return "this conversation is gone: type /new"
    return {"turn_limit": "it searched too long without an answer; ask something narrower", "terminated": "stopped"}.get(text, text)


def probe(*extra):
    """Starts the app with a budget of 0 tokens: it checks the sign-in and its options, then stops before asking a model.
    -> (exit code, what it said)"""
    with tempfile.TemporaryDirectory() as d:
        try:
            r = subprocess.run([cli(), "-p", *LOCKED, "--max-tokens", "0", *extra], input="hello", capture_output=True, text=True,
                               errors="replace", timeout=90, cwd=d, env=env(keep=False))
        except subprocess.TimeoutExpired:
            raise Failed("Mistral's app did not answer; try again in a minute")
        except OSError as e:
            raise Failed(f"Mistral's app does not start: {e.strerror}")
    return r.returncode, [one_line(x, 2000) for x in r.stderr.splitlines() if x.strip()]


def signed_in():
    code, said = probe()
    if code in (0, 3):      # 3 = it stopped at the budget
        return True
    if SIGNED_OUT.search(reason(said)):
        return False
    raise Failed(why(said))


def models():
    """The names of the plan's models: the app lists them when it is given a wrong one."""
    _, said = probe("--model", "?")
    found = re.search(r"Available: (.+)", reason(said))
    if not found:
        raise Failed(why(said))
    return [one_line(x, 80) for x in found.group(1).split(",")]


def install():
    note("Vibe is Mistral's own app for its models. It signs in with your Mistral account, no API key.")
    note("It is not on this Mac yet. It takes about 400 MB in ~/.local, with its own Python and `uv`, which manages it, and may add "
         "~/.local/bin to the PATH in your shell settings.")
    input(f"\n  {B}Enter{N} = install it now   ·   Ctrl-C = not now ")
    with tempfile.TemporaryDirectory() as d:
        script = os.environ.get("MT_MISTRAL_INSTALLER") or os.path.join(d, "install.sh")
        if not os.environ.get("MT_MISTRAL_INSTALLER") and subprocess.run(
                ["/usr/bin/curl", "--proto", "=https", "-fsSL", "--max-time", "60", INSTALLER, "-o", script]).returncode:
            raise Failed("the installer could not be downloaded")
        path = os.path.expanduser("~/.local/bin") + ":" + os.environ.get("PATH", "/usr/bin:/bin")      # it fails when its folder is not on it
        subprocess.run(["/bin/bash", script], env={**os.environ, "PATH": path})
        if not cli():
            raise Failed("the installation did not finish")


def login(other=False):
    print()
    note("Mistral's sign-in opens now. Choose “Launch browser” there, not an API key: only the account uses your plan.")
    if other:
        note("For another account, sign out of mistral.ai in your browser first.")
    input(f"\n  {B}Enter{N} = go on   ·   Ctrl-C = not now ")
    e = env()
    subprocess.run([cli(), "--setup"], env=e)
    if not signed_in():
        raise Failed("the sign-in did not finish")


def ask(question, effort="", model="", previous="", on_text=None, on_step=None, keep=False):
    """-> {text, id, sources, denied}. Raises Failed."""
    exe = cli()
    if not exe:
        raise Failed("Mistral is not set up yet: click ▷ Mistral in a tab")
    texts, sources, denied, started = [], {}, False, previous
    with tempfile.TemporaryDirectory() as d, tempfile.TemporaryFile("w+", errors="replace") as notes:
        empty, role = os.path.join(d, "empty"), os.path.join(d, "role.txt")      # the temp folder: its path does not name the user
        os.mkdir(empty)
        with open(role, "w") as f:
            f.write(ROLE)
        # the question goes on stdin: arguments are visible to every program on the Mac
        cmd = [exe, "-p", "--output", "streaming", *LOCKED, "--system-prompt-file", role]
        for flag, value in (("--resume", previous),) if previous else (("--thinking", effort), ("--model", model)):
            cmd += [flag, value] if value else []
        try:
            proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=notes, text=True, errors="replace", cwd=empty,
                                    env=env(keep))
        except OSError as e:
            raise Failed(f"Mistral's app does not start: {e.strerror}")
        try:
            try:
                proc.stdin.write(question)
                proc.stdin.close()
            except BrokenPipeError:
                pass
            for line in proc.stdout:      # one finished message or step per line
                try:
                    ev = json.loads(line)
                    kind = ev.get("type")
                except (ValueError, AttributeError):
                    continue
                started = ev.get("sessionId") or started
                if kind == "message" and ev.get("role") == "assistant" and (ev.get("outcome") or {}).get("type") != "discarded":
                    text = clean("\n\n".join(c.get("text") or "" for c in ev.get("content") or [] if c.get("type") == "text")).strip()
                    if text:
                        if on_text:
                            on_text(("\n\n" if texts else "") + text)
                        texts.append(text)
                elif kind == "effect":
                    detail, state = ev.get("detail") or {}, ev.get("state") or {}
                    tool, output = (detail.get("toolName") or "").split(".")[-1], state.get("output") or {}
                    if tool in ("web_search", "web_fetch"):
                        if on_step:
                            on_step(one_line((detail.get("display") or {}).get("summary") or tool.replace("_", " "), 160))
                        for s in output.get("sources") or []:
                            if re.match("https?://", s.get("url") or ""):
                                sources["".join(clean(s["url"]).split())] = one_line(s.get("title"), 100)
                    elif (state.get("error") or {}).get("code") == "tool_denied":
                        denied = True
            rc = proc.wait()
        finally:
            finish(proc)
        notes.seek(0)
        said = [one_line(x, 300) for x in notes.read().splitlines() if x.strip()]
    if rc:
        raise Failed(why(said))
    text = "\n\n".join(texts)
    if not text:
        raise Failed("Mistral returned an empty answer")
    return {"text": text, "id": started, "denied": denied, "sources": [(t, u) for u, t in sources.items() if u not in text][:8]}


def links(a):
    return ["Sources:"] + [f"  {title}\n    {url}" if title else "  " + url for title, url in a["sources"]] if a["sources"] else []


class Tab:
    name = NAME
    prompt = "\x01\x1b[38;2;" + FLAG[2] + "m\x02▌ \x01" + N + "\x02"
    help = f"""  /new             forget this conversation, start another
  /model [NAME]    another model, in a new conversation; without a name: the list
  /effort LEVEL    off, low, medium, high, xhigh or max, in a new conversation
                   (higher = slower, uses more of your plan)
  /usage           where to see what is left of your plan
  /open            Mistral's full app, which can also work on files (it asks first)
  /login           use another Mistral account
  /quit            back to the shell (Ctrl-D too); Ctrl-C stops an answer"""

    def __init__(self):
        self.previous, self.model, self.effort = "", *defaults()

    def screen(self):
        print(f"\n \x1b[38;2;{FLAG[2]}m▆{N} {B}{shade(NAME)}  {G}Mistral's AI, on your account · /help{N}\n")
        # each block of the logo is a cell with a coloured background: no gaps between the rows, whatever the font
        art = re.sub(r"\x1b\[38;2;([\d;]+)m([^\x1b]*)\x1b\[0m",
                     lambda m: re.sub("█+", lambda b: f"\x1b[48;2;{m.group(1)}m{' ' * len(b.group())}{N}", m.group(2)),
                     webchat.logo("mistral", lambda x, y: FLAG[min(4, int(y * 5 + 0.001))]))
        wide = shutil.get_terminal_size().columns
        hello = " " * max(0, (wide - 7) // 2) + B + shade("Bonjour") + "\n" + " " * max(0, (wide - 25) // 2) + G + "How can I help you today?" + N + "\n"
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
        elif word == "/effort" and arg in ("off", "low", "medium", "high", "xhigh", "max"):
            self.effort, self.previous = arg, ""      # a conversation keeps the effort and model it started with
            print(f"  {G}Effort {arg}, in a new conversation.{N}")
        elif word == "/model" and WORD.fullmatch(arg):
            known = models()
            if arg not in known:
                raise Failed(f"no model {arg} on your plan. There is: {', '.join(known)}")
            self.model, self.previous = arg, ""
            print(f"  {G}Model {arg}, in a new conversation.{N}")
        elif word == "/model" and not arg:
            print("".join(f"  {m}{G}{' (this tab)' if m == self.model else ''}{N}\n" for m in models()))
        elif word == "/usage":
            note(f"Your plan and what is left of it: {PLAN_PAGE}. Mistral's full app shows it too: /open, then /usage.", G)
            print()
        elif word == "/login":
            self.previous = ""
            login(other=True)
        elif word == "/open":
            subprocess.run([cli()], env=without_key())
        else:
            return False
        return True

    def ask(self, question, board, on_text, on_step):
        print(f"  {G}… thinking (Ctrl-C stops){N}", flush=True)
        a = ask(question, self.effort, self.model, self.previous, on_text, on_step, keep=True)
        self.previous = a["id"] or self.previous
        lines = links(a)
        if a["denied"]:
            lines.append("It wanted to use something on this Mac: switched off here. /open = the full app.")
        return {"text": a["text"], "lines": lines, "use": NAME + " · your Mistral account"}


def defaults():
    """Settings mistral.model and mistral.effort; "" = Mistral's choice."""
    return tuple(x if WORD.fullmatch(x) and x != "null" else "" for x in (webchat.setting("mistral.model"), webchat.setting("mistral.effort")))


def cmd_ask(argv):
    got, question = webchat.words(argv, "--effort", "--model")
    for flag, value in got.items():
        if value and not WORD.fullmatch(value):
            raise Failed(f"{flag} is one word")
    model, effort = defaults()
    a = ask(question, got["--effort"] or effort, got["--model"] or model)
    print("\n".join([a["text"], ""] + links(a) + ([""] if a["sources"] else []) + ["Mistral · the user's Mistral account"]))


def cmd_status(_):
    if not cli():
        raise Failed("Mistral's app is not installed: click ▷ Mistral in a tab")
    if not signed_in():
        raise Failed("not signed in to Mistral: click ▷ Mistral in a tab")
    print("signed in to Mistral")


if __name__ == "__main__":
    webchat.main("mistral", __doc__, {"": lambda _: webchat.chat(Tab()), "chat": lambda _: webchat.chat(Tab()), "ask": cmd_ask, "status": cmd_status})
