#!/usr/bin/python3 -I
"""Perplexity in a tab, and as a helper for Claude and ChatGPT (Perplexity Agent API: a written answer from a web search).

  pplx.py                                    chat (what ▷ Perplexity starts); /help lists its commands
  pplx.py ask [--effort E] [question]        one question (or on stdin): answer, cited sources, cost; exit 1 on failure
  pplx.py key                                save the API key in the macOS Keychain (typed hidden)
  pplx.py key status                         is there a key? (never prints it)

Effort = Perplexity's own levels, cheapest first: fast, low, medium, high, xhigh, ultra (setting perplexity.effort).
Key: $PERPLEXITY_API_KEY, else the Keychain item "multitasktmux-perplexity". It is sent to api.perplexity.ai only.
Perplexity bills each question to the API account; the cost it reports is shown under every answer.
"""
import getpass
import json
import os
import re
import select
import signal
import subprocess
import sys
import termios
import unicodedata
import urllib.error
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, HERE)
EFFORTS = ("fast", "low", "medium", "high", "xhigh", "ultra")
API = "https://api.perplexity.ai/v1/agent"
KEY_PAGE = "https://console.perplexity.ai/project/keys"
KEYCHAIN = os.environ.get("MT_PPLX_KEYCHAIN") or "multitasktmux-perplexity"
G, T, B, R, N = "\x1b[38;5;245m", "\x1b[38;5;44m", "\x1b[1m", "\x1b[38;5;203m", "\x1b[0m"
LOGO = "\x1b[38;2;38;92;102m"      # quiet turquoise, behind the text like the logo of ChatGPT's start screen
HELP = """  /new             forget this conversation, start another
  /effort LEVEL    fast, low, medium, high, xhigh, ultra (higher = deeper, slower, dearer)
  /key             save another API key
  /quit            back to the shell (Ctrl-D too); Ctrl-C stops an answer"""


class Failed(Exception):
    """Something to tell the user in one line."""


def clean(text):
    """Text from the web, for a terminal: no escape or control characters except newline and tab."""
    return "".join(c for c in str(text) if c in "\n\t" or unicodedata.category(c)[0] != "C")


def api_url():
    url = os.environ.get("MT_PPLX_URL")
    if not url:
        return API
    if urllib.parse.urlsplit(url).hostname not in ("127.0.0.1", "localhost"):   # tests only: the key goes nowhere else
        raise Failed("MT_PPLX_URL may only point at localhost")
    return url


# ---- key
def get_key():
    key = (os.environ.get("PERPLEXITY_API_KEY") or "").strip()
    if key:
        return key
    r = subprocess.run(["/usr/bin/security", "find-generic-password", "-s", KEYCHAIN, "-w"], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else ""


def save_key():
    print(f"  Create a key at {KEY_PAGE} (the API is billed per use).")
    key = getpass.getpass("  Paste it here (it stays hidden), then Enter: ").strip()
    if not key:
        return False
    if not re.fullmatch(r"[A-Za-z0-9_\-]{16,200}", key):
        print(f"  {R}That does not look like an API key; nothing saved.{N}")
        return False
    # on stdin, not as an argument: arguments are visible to every program on the Mac
    cmd = f'add-generic-password -U -a "{getpass.getuser()}" -s "{KEYCHAIN}" -w "{key}"\n'
    subprocess.run(["/usr/bin/security", "-i"], input=cmd, capture_output=True, text=True)
    r = subprocess.run(["/usr/bin/security", "find-generic-password", "-s", KEYCHAIN, "-w"], capture_output=True, text=True)
    if r.stdout.strip() != key:
        print(f"  {R}The Keychain did not accept the key.{N}")
        return False
    print("  Saved in the Keychain.")
    return True


def default_effort():
    r = subprocess.run([os.path.join(HERE, "settings.sh"), "get", "perplexity.effort"], capture_output=True, text=True)
    return r.stdout.strip() if r.stdout.strip() in EFFORTS else "low"


# ---- one question
def explain(err):
    try:
        said = json.loads(err.read(20000)).get("error") or {}
        said = said.get("message", "") if isinstance(said, dict) else str(said)
    except (ValueError, AttributeError, OSError):
        said = ""
    said = clean(said)[:300]
    if err.code in (401, 403):
        return f"Perplexity rejected the API key ({err.code}). Save another one: /key in the tab, or `pplx.py key`"
    if err.code == 402:
        return "the Perplexity API account has no credit left"
    if err.code == 429:
        return f"too many requests or no credit left (429). {said}".strip()
    return f"Perplexity answered {err.code}. {said}".strip()


def events(resp):
    """Server-sent events: the JSON of every data block."""
    data = []
    for raw in resp:
        line = raw.decode("utf-8", "replace").rstrip("\r\n")
        if line.startswith("data:"):
            data.append(line[5:].lstrip())
        elif not line and data:
            text, data = "\n".join(data), []
            if text == "[DONE]":
                return
            try:
                ev = json.loads(text)
            except ValueError:
                continue
            if isinstance(ev, dict):
                yield ev


def ask(question, effort, key, previous=None, on_text=None, on_search=None):
    """-> {text, sources: [(id, title, url)], cost, id}. Raises Failed. Nothing is retried: every request is billed."""
    body = {"effort": effort, "input": question, "stream": True}
    if previous:
        body["previous_response_id"] = previous
    req = urllib.request.Request(api_url(), data=json.dumps(body).encode(), headers={
        "Authorization": "Bearer " + key, "Content-Type": "application/json", "Accept": "text/event-stream",
        "User-Agent": "MultitaskTmux"})
    parts, found, done = [], {}, None

    def collect(item):
        if not isinstance(item, dict) or item.get("type") != "search_results":
            return
        for r in item.get("results") or []:
            if isinstance(r, dict) and r.get("url"):
                url = "".join(clean(r["url"]).split())
                found.setdefault(str(r.get("id")), (" ".join(clean(r.get("title") or url).split())[:100], url))

    try:
        with urllib.request.urlopen(req, timeout=600) as resp:
            for ev in events(resp):
                kind = ev.get("type")
                if kind == "response.output_text.delta":
                    bit = clean(ev.get("delta") or "")
                    parts.append(bit)
                    if on_text:
                        on_text(bit)
                elif kind == "response.output_item.done":
                    item = ev.get("item") or {}
                    collect(item)
                    if on_search and item.get("type") == "search_results" and item.get("queries"):
                        on_search([" ".join(clean(q).split()) for q in item["queries"]])
                elif kind in ("response.completed", "response.incomplete"):
                    done = ev.get("response") or {}
                    break
                elif kind in ("response.failed", "error"):
                    e = (ev.get("response") or {}).get("error") or ev.get("error") or ev
                    raise Failed("Perplexity could not answer: " + clean(e.get("message") if isinstance(e, dict) else e)[:300])
    except urllib.error.HTTPError as e:
        raise Failed(explain(e))
    except (urllib.error.URLError, OSError) as e:
        raise Failed(f"Perplexity is not reachable: {getattr(e, 'reason', e)}")
    if done is None:
        raise Failed("the connection ended before the answer was complete")
    texts = []
    for item in done.get("output") or []:
        collect(item)
        if isinstance(item, dict) and item.get("type") == "message":
            texts += [c.get("text") or "" for c in item.get("content") or [] if c.get("type") == "output_text"]
    text = clean("".join(texts)).strip() or "".join(parts).strip()
    if not text:
        raise Failed("Perplexity returned an empty answer")
    if not parts and on_text:
        on_text(text)
    cited = []
    for group in re.findall(r"\[((?:web:)?\d+(?:\s*,\s*(?:web:)?\d+)*)\]", text):
        for n in re.findall(r"\d+", group):
            if n in found and n not in cited:
                cited.append(n)
    # an answer that links its sources in the text cites none by number: then the first results are listed
    label = "Sources" if cited else "Search results"
    ids = cited or [n for n in found if found[n][1] not in text][:5]
    cost = ((done.get("usage") or {}).get("cost") or {}).get("total_cost")
    return {"text": text, "label": label, "sources": [(n, *found[n]) for n in ids], "id": done.get("id"),
            "cost": cost if isinstance(cost, (int, float)) else None, "cut": done.get("status") == "incomplete"}


def footer(a, effort, total=None):
    out = []
    if a["cut"]:
        out.append("[Perplexity stopped before the end of this answer]")
    if a["sources"]:
        out.append(a["label"] + ":")
        out += [f"[{n}] {title}\n    {url}" for n, title, url in a["sources"]]
    money = f"${a['cost']:.4f}" if a["cost"] is not None else "cost not reported"
    if total is not None and a["cost"] is not None and total > a["cost"]:
        money += f" (this tab ${total:.4f})"
    return out, f"Perplexity · effort {effort} · {money}"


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
    if effort not in EFFORTS:
        raise Failed("--effort is one of " + ", ".join(EFFORTS))
    question = " ".join(words).strip()
    if question in ("", "-"):
        question = sys.stdin.read().strip()
    if not question:
        raise Failed("empty question")
    key = get_key()
    if not key:
        raise Failed("no Perplexity API key yet. Click ▷ Perplexity in a tab, or run `pplx.py key` in a terminal")
    a = ask(question, effort, key)
    lines, money = footer(a, effort)
    print("\n".join([a["text"], ""] + lines + ["", money]))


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

    def cost(self, total):
        if not self.pane:
            return
        try:
            import mt_state
            path = mt_state.state_path(self.pane) + ".status.json"
            with open(path + ".tmp", "w") as f:
                json.dump({"cost_usd": round(total, 6)}, f)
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
    """One question. Pasted lines arrive together and stay one question (each request is billed)."""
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
    print(f"\n {T}{B}◈ Perplexity{N}  answers from the web, with sources  {G}effort {effort} · /help{N}\n")
    print("\x1b[?7l" + logo() + "\x1b[?7h")      # no line wrap: a tab that is just being resized must not break it
    board.state("ready")
    key = get_key()
    while not key:
        print("  No API key saved yet. A Perplexity Pro subscription is not one: the API has its own.")
        try:
            if not save_key():
                print("  Click ▷ Perplexity again when you have it.\n")
                return
        except (EOFError, KeyboardInterrupt):
            print()
            return
        key = get_key()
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
            elif word == "/effort" and arg in EFFORTS:
                effort = arg
                print(f"  {G}Effort {effort}.{N}")
            elif word == "/key":
                try:
                    key = get_key() if save_key() else key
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

        def on_search(queries):
            print(("\n" if begun else "") + f"  {G}· {' · '.join(queries)[:200]}{N}", flush=True)
        try:
            a = ask(q, effort, key, previous, on_text, on_search)
        except KeyboardInterrupt:
            print(f"\n  {G}Stopped.{N}\n")
            board.state("ready")
            continue
        except Failed as e:
            print(f"\n  {R}{e}{N}\n")
            board.state("input", "question", "question", str(e))
            continue
        previous, total = a["id"] or previous, total + (a["cost"] or 0)
        lines, money = footer(a, effort, total)
        print("\n" + ("\n" + G + "\n".join(lines) + N + "\n" if lines else "") + f"\n{G}{money}{N}\n")
        board.cost(total)
        try:
            import mt_last
            summary = mt_last.last_line(a["text"])
        except Exception:
            summary = a["text"][:200]
        board.state("review", "answer", "answer", summary)


def main():
    argv = sys.argv[1:]
    try:
        if not argv or argv == ["chat"]:
            chat()
        elif argv[0] == "ask":
            cmd_ask(argv[1:])
        elif argv == ["key"]:
            sys.exit(0 if save_key() else 1)
        elif argv == ["key", "status"]:
            print("a Perplexity API key is available" if get_key() else "no Perplexity API key")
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
