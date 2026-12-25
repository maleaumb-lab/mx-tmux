#!/usr/bin/python3 -I
"""Perplexity in a tab, and as a helper for Claude and ChatGPT, on your own Perplexity account (no API key).

  pplx.py                                    chat (what ▷ Perplexity starts); /help lists its commands
  pplx.py ask [--effort E] [question]        one question (or on stdin): answer, sources; exit 1 on failure
  pplx.py status                             which of the two ways below a question would take

Two ways to an answer (setting perplexity.answers: auto, browser or app):
  app       Perplexity's own command-line app (`perplexity computer exec`), signed in with your account. Automatic. Its sessions
            use the plan's Computer usage or credits, which free and promotional plans do not have. They run in Perplexity's
            cloud: this Mac is never connected, so they see no files here and run nothing here.
  browser   The question opens on perplexity.ai in your browser, as an ordinary search. You click Copy under the answer and
            press Enter in the tab. Nothing reads the page: Perplexity's terms do not allow that.
  auto      the app when it is signed in to an account with Computer usage or credits, else the browser.
"""
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import urllib.parse

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import webchat  # noqa: E402
from webchat import B, G, N, R, Failed, clean, finish, note, number, one_line  # noqa: E402

EFFORT = re.compile(r"[a-z][a-z0-9_-]{0,20}")      # the names are Perplexity's: `/effort` lists them
INSTALLER = "https://releases.perplexity.ai/install.sh"
USAGE_PAGE = "https://www.perplexity.ai/account/usage"
SITE = "https://www.perplexity.ai/"
T = "\x1b[38;5;44m"


# ---- Perplexity's own app
def cli():
    """Its full path, or ''. MT_PPLX_BIN: another copy (tests)."""
    for path in (os.environ.get("MT_PPLX_BIN"), None if os.environ.get("MT_PPLX_BIN") else os.path.expanduser("~/.local/bin/perplexity")):
        if path and os.access(path, os.X_OK):
            return path
    return "" if os.environ.get("MT_PPLX_BIN") else shutil.which("perplexity") or ""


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


def has_usage():
    """Does this account have something the app can use? None: Perplexity did not say."""
    try:
        r = subprocess.run([cli(), "--json", "computer", "usage"], capture_output=True, text=True, timeout=40, stdin=subprocess.DEVNULL)
        u = json.loads(r.stdout)
        left = (u.get("balance") or {}).get("credits")
        return bool(u.get("included")) or (number(left) and left > 0)
    except (OSError, ValueError, AttributeError, subprocess.TimeoutExpired):
        return None


def install():
    note("Perplexity's own command-line app: about 80 MB, in ~/.local. Nothing starts in the background.")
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


def why(code, said=""):
    return {3: "you are not signed in to Perplexity. Click ▷ Perplexity in a tab, or type /login there",
            4: "Perplexity no longer accepts this sign-in. Click ▷ Perplexity in a tab, or type /login there",
            6: "this Perplexity account may not use the command-line app: it needs Pro, Max or Enterprise",
            7: "Perplexity is busy or not reachable; try again in a few minutes",
            8: "Perplexity's app is too old: run `perplexity update` in a terminal",
            9: f"your plan's usage or credits are used up: {USAGE_PAGE}"}.get(code) or said or f"Perplexity stopped (code {code})"


def wanted(ev):
    """What the session asks for, in words."""
    out = [one_line(ev.get("title"))]
    for q in ev.get("questions") or []:
        choices = " / ".join(one_line(o.get("label"), 60) for o in q.get("options") or [])
        out.append(one_line(q.get("prompt"), 400) + (f" ({choices})" if choices else ""))
    return "\n".join(dict.fromkeys(x for x in out if x))


def ask_app(question, effort, previous=None, on_text=None, on_step=None):
    """-> {text, sources, files, credits, total, id, url, asks}. Raises Failed. Nothing is retried: every session counts."""
    exe = cli()
    if not exe:
        raise Failed("Perplexity's app is not installed: click ▷ Perplexity in a tab, then /app")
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
            finish(proc)      # stopped by the user or the board: the app stops its session, then ends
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
        raise Failed(why(rc, message or (said[-1] if said else "")) + where, rc)
    if not out["text"] and not out["files"]:
        raise Failed("Perplexity returned an empty answer" + where)
    return out


# ---- your browser
def opener(url):
    subprocess.run([os.environ.get("MT_OPEN") or "/usr/bin/open", url], capture_output=True)


def clipboard(text=None):
    env = {**os.environ, "LC_CTYPE": "UTF-8"}
    if text is not None:
        subprocess.run([os.environ.get("MT_COPY") or "/usr/bin/pbcopy"], input=text, text=True, env=env)
        return text
    r = subprocess.run([os.environ.get("MT_PASTE") or "/usr/bin/pbpaste"], capture_output=True, text=True, errors="replace", env=env)
    return r.stdout


def open_question(question):
    """-> what the clipboard holds now: the answer is what is copied after it."""
    url = SITE + "search?q=" + urllib.parse.quote(question)
    if len(url) < 4000:
        opener(url)
        return clipboard()
    clipboard(question)
    opener(SITE)
    note("The question is long: it is on your clipboard. Paste it on the page (Cmd-V) and send it.")
    return question


def copied(before, ask=input):
    """Waits for Enter, then takes the answer the user copied. The clipboard is read then, and only then."""
    while True:
        ask(f"  {B}Enter{N} = I clicked Copy   ·   Ctrl-C = never mind ")
        text = clean(clipboard()).strip()
        if text and text != clean(before).strip():
            return text
        note("Nothing new on the clipboard yet: click Copy under the answer first.", R)


def ask_browser(question):
    before = open_question(question)
    note("Your question is open on perplexity.ai. When the answer is there, click Copy under it and come back here.")
    text = copied(before)
    return {"text": text, "lines": [], "use": "Perplexity · copied from your browser"}


def popup(question):
    """For a helper: nobody looks at its session, so the question goes to a window on the board."""
    r = subprocess.run(["tmux", "list-clients", "-F", "#{client_activity}\t#{client_name}\t#{session_name}"], capture_output=True, text=True)
    clients = sorted(c.split("\t") for c in r.stdout.splitlines() if "\tagent-" not in c)
    if not clients:
        raise Failed("Perplexity needs you for this (Copy in the browser), and no board is open on screen")
    with tempfile.TemporaryDirectory() as d:
        with open(os.path.join(d, "question"), "w") as f:
            f.write(question)
        env = " ".join(f"{k}={shlex.quote(os.environ[k])}" for k in ("MT_OPEN", "MT_PASTE", "MT_COPY") if os.environ.get(k))
        subprocess.run(["tmux", "display-popup", "-c", clients[-1][1], "-E", "-w", "78", "-h", "18", "-T", " ◈ A question for Perplexity ",
                        f"{env} {shlex.quote(os.path.realpath(__file__))} _popup {shlex.quote(d)}"], capture_output=True)
        try:
            with open(os.path.join(d, "answer")) as f:
                return f.read()
        except OSError:
            raise Failed("the question was not answered: its window on the board was closed. Do not ask again unless the user wants it")


def cmd_popup(argv):
    d = argv[0]
    with open(os.path.join(d, "question")) as f:
        question = f.read()
    print()
    note("A tab of the board wants to ask Perplexity, in your browser:")
    note(one_line(question, 420), T)
    if input(f"\n  {B}Enter{N} = open it   ·   n = no ").strip():
        return
    before = open_question(question)
    print()
    note("Click Copy under the answer, then come back here.")
    while True:
        text = copied(before)
        print()
        note(one_line(text, 300), G)
        if not input(f"\n  {B}Enter{N} = send this back to the tab   ·   n = no, I will copy again ").strip():
            break
        before = text
    with open(os.path.join(d, "answer"), "w") as f:
        f.write(text)


# ---- which way
def way():
    """-> ("app" or "browser", why the browser)."""
    chosen = webchat.setting("perplexity.answers")
    if chosen in ("app", "browser"):
        return chosen, ""
    if not cli():
        return "browser", ""
    signed, allowed, _, email = account()
    if not signed:
        return "browser", ""
    if not allowed or has_usage() is False:
        return "browser", f"{email or 'This account'} has no Computer usage or credits for Perplexity's app"
    return "app", ""


def app_use(a):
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
    return {**a, "lines": out, "use": "Perplexity subscription · " + use}


class Tab:
    name = "Perplexity"
    prompt = "\x01" + T + B + "\x02◈ \x01" + N + "\x02"
    help = """  /new             forget this conversation, start another
  /browser         answers through your browser: ordinary searches, you click Copy
  /app             answers from Perplexity's app: automatic, needs Computer usage or credits
  /login           use another Perplexity account in the app
  /usage           what the app may still use
  /effort [LEVEL]  how hard the app thinks (higher = more credits); without a level: the list
  /quit            back to the shell (Ctrl-D too); Ctrl-C stops an answer"""

    def __init__(self):
        effort = webchat.setting("perplexity.effort")
        self.effort = effort if EFFORT.fullmatch(effort) else ""      # "" = the account's own default
        self.previous, self.way = None, "browser"

    def screen(self):
        print(f"\n {T}{B}◈ Perplexity{N}  answers from the web, with sources  {G}/help{N}\n")
        # no line wrap: a tab that is just being resized must not break it
        print("\x1b[?7l" + webchat.logo("pplx", lambda x, y: "38;92;102") + "\x1b[?7h")

    def set_up(self):
        self.way, reason = way()
        if reason:
            note(reason + ", so answers come through your browser.", G)
        self.say_way()

    def say_way(self):
        if self.way == "browser":
            note("Questions open on perplexity.ai as ordinary searches. Click Copy under the answer, then Enter here.", G)
        else:
            _, _, plan, email = account()
            note(f"Your {plan + ' ' if plan else ''}subscription{' (' + email + ')' if email else ''} · questions run in Perplexity's cloud, not on this Mac", G)
        print()

    def use_app(self):
        if not cli():
            input(f"  {B}Enter{N} = install Perplexity's app   ·   Ctrl-C = not now ")
            install()
        signed, allowed, _, email = account()
        if not signed:
            login()
            signed, allowed, _, email = account()
        if not signed:
            raise Failed("you are not signed in; answers stay in your browser")
        if not allowed or has_usage() is False:
            raise Failed(f"{email or 'This account'} has no Computer usage or credits ({USAGE_PAGE}); answers stay in your browser. /login = another account")
        self.way, self.previous = "app", None

    def command(self, word, arg):
        if word == "/new":
            self.previous = None
            print(f"  {G}New conversation.{N}")
        elif word == "/browser":
            self.way, self.previous = "browser", None
            self.say_way()
        elif word == "/app":
            self.use_app()
            self.say_way()
        elif word == "/login":
            if cli():
                switch(account()[3])
            self.use_app()
            self.say_way()
        elif word == "/effort" and EFFORT.fullmatch(arg):
            self.effort, self.previous = arg, None      # a session keeps the effort it started with
            print(f"  {G}Effort {arg} in the app, from a new conversation on.{N}")
        elif word in ("/effort", "/usage"):
            if not cli():
                raise Failed("only Perplexity's app has that, and it is not installed: /app")
            r = subprocess.run([cli(), "computer"] + (["usage"] if word == "/usage" else ["models", "--efforts"]), capture_output=True,
                               text=True, stdin=subprocess.DEVNULL)
            print(clean(r.stdout if r.returncode == 0 else "  " + why(r.returncode, one_line(r.stderr))).rstrip() + "\n")
        else:
            return False
        return True

    def ask(self, question, board, on_text, on_step):
        if self.way == "app":
            print(f"  {G}… searching (Ctrl-C stops){N}", flush=True)
            try:
                a = app_use(ask_app(question, self.effort, self.previous, on_text, on_step))
                self.previous = a["id"] or self.previous
                return a
            except Failed as e:
                if e.code != 9:
                    raise
                print()
                note("The plan's Computer usage or credits are used up. This tab goes on through your browser.", G)
                self.way, self.previous = "browser", None
        board.state("input", "copy", "question", "Copy Perplexity's answer in the browser, then press Enter")
        a = ask_browser(question)
        on_text(a["text"])
        return a


def cmd_ask(argv):
    got, question = webchat.words(argv, "--effort")
    effort = got["--effort"] or webchat.setting("perplexity.effort")
    if effort and not EFFORT.fullmatch(effort):
        raise Failed("--effort is one word, a level of `perplexity computer models --efforts`")
    if way()[0] == "app":
        try:
            a = app_use(ask_app(question, effort))
            print("\n".join([a["text"], ""] + a["lines"] + ["", a["use"]]))
            if a["asks"]:
                raise Failed("no full answer: it asks something first: " + a["asks"])
            return
        except Failed as e:
            if e.code != 9:
                raise
    print(popup(question) + "\n\nPerplexity · copied by the user from the browser")


def cmd_status(_):
    which, reason = way()
    if which == "browser":
        print("answers come through the browser" + (f": {reason}" if reason else ""))
    else:
        _, _, plan, email = account()
        print("answers come from Perplexity's app" + (f" ({' '.join(x for x in (plan, email) if x)})"))


if __name__ == "__main__":
    webchat.main("perplexity", __doc__, {"": lambda _: webchat.chat(Tab()), "chat": lambda _: webchat.chat(Tab()), "ask": cmd_ask,
                                         "status": cmd_status, "_popup": cmd_popup})
