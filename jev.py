#!/usr/bin/python3 -I
"""Jev (TypeSafe AI) in a tab, and as a helper for Claude and ChatGPT. Jev does not write text: it answers a question about a text you
give it, with a choice and how sure it is.

  jev.py                      chat (what ▷ Jev starts); /help lists its commands
  jev.py ask [question]       one request, as argument or on stdin; exit 1 on failure
  jev.py status               is there a key, and does TypeSafe accept it?

A request is a question, `::`, and the text:
  Is this customer angry? :: I was charged twice!                     yes or no
  What is it about? [billing, bug, other] :: I was charged twice!     one of these
  How urgent is it? [can wait < this week < today] :: ...             a level, lowest first
Several questions about one text: one per line before `::`.

There is no subscription: TypeSafe bills an API key per use. The key is kept in the macOS Keychain (item multitasktmux-jev), or taken
from $TYPESAFE_API_KEY, and goes to api.typesafe.ai only. API: https://docs.typesafe.ai/api/system-one
"""
import getpass
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import webchat  # noqa: E402
from webchat import B, G, N, Failed, clean, note, number, one_line  # noqa: E402

KEYCHAIN = os.environ.get("MT_JEV_KEYCHAIN") or "multitasktmux-jev"
KEY_PAGE = "https://console.typesafe.ai/keys"
WORD = re.compile(r"[a-z0-9][a-z0-9._-]{0,60}")
PINK = "229;81;186"
P = f"\x1b[38;2;{PINK}m"
HOW = "write the question, then :: and the text. For example: Is this customer angry? :: I was charged twice!"


# ---- the key
def get_key():
    key = (os.environ.get("TYPESAFE_API_KEY") or "").strip()
    if key:
        return key
    r = subprocess.run(["/usr/bin/security", "find-generic-password", "-s", KEYCHAIN, "-w"], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else ""


def save_key():
    note("Jev has no subscription: TypeSafe bills an API key per use. Its price list: https://typesafe.ai/pricing")
    note(f"Create a key at {KEY_PAGE}")
    key = getpass.getpass("\n  Paste it here (it stays hidden), then Enter: ").strip()
    if not key:
        raise Failed("no key was given")
    if not re.fullmatch(r"[A-Za-z0-9_.\-]{16,300}", key):
        raise Failed("that does not look like an API key; nothing was saved")
    models(key)      # refused by TypeSafe = not saved
    # on stdin, not as an argument: arguments are visible to every program on the Mac
    subprocess.run(["/usr/bin/security", "-i"], input=f'add-generic-password -U -a "{getpass.getuser()}" -s "{KEYCHAIN}" -w "{key}"\n',
                   capture_output=True, text=True)
    r = subprocess.run(["/usr/bin/security", "find-generic-password", "-s", KEYCHAIN, "-w"], capture_output=True, text=True)
    if r.stdout.strip() != key:
        raise Failed("the Keychain did not accept the key")
    note("Saved in the Keychain.", G)


# ---- the API
class Stay(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *_):      # a redirect would take the key to another address
        return None


def call(path, key, body=None):
    base = "https://api.typesafe.ai"
    other = os.environ.get("MT_JEV_URL") or ""      # tests: only this Mac, never another server
    if re.fullmatch(r"http://127\.0\.0\.1:\d+", other):
        base = other
    req = urllib.request.Request(base + path, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + key, "Content-Type": "application/json", "User-Agent": "mx-tmux"})
    try:
        with urllib.request.build_opener(Stay).open(req, timeout=60) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        raise Failed(explain(e))
    except (urllib.error.URLError, OSError) as e:
        raise Failed(f"TypeSafe is not reachable; check the connection ({one_line(str(getattr(e, 'reason', e)), 120)})")
    except ValueError:
        raise Failed("TypeSafe sent an answer that cannot be read; try again")


def explain(e):
    try:
        said = json.loads(e.read(20000)).get("detail") or ""
        if isinstance(said, list) and said:
            said = said[0].get("msg")
        elif isinstance(said, dict):
            said = said.get("message") or json.dumps(said)
    except (ValueError, AttributeError, OSError):
        said = ""
    said = one_line(str(said or ""), 240)
    if e.code in (401, 403):
        return "TypeSafe does not accept the API key. Click ▷ Jev in a tab, or type /login there"
    if e.code == 402:
        return f"the TypeSafe account has no credit left: {KEY_PAGE}"
    if e.code in (429, 529):
        return "TypeSafe is busy or your limit is reached; try again in a minute"
    return f"TypeSafe answered {e.code}" + (f": {said}" if said else "")


def models(key):
    return call("/v1/models", key)


# ---- a request
def parse(request, text=""):
    """-> ({name: question for the API}, {name: its words}, text). text = the one asked about before, when there is no `::`."""
    asked, mark, given = request.partition("::")
    text = given.strip() if mark else text
    lines = [line.strip() for line in asked.splitlines() if line.strip()]
    if not lines or not text:
        raise Failed(HOW)
    questions, words = {}, {}
    for i, line in enumerate(lines, 1):
        m = re.fullmatch(r"(.*?)\s*\[([^\[\]]+)\]", line)
        q = {"type": "noul", "instructions": line}
        if m:
            sign = next((s for s in "<|," if s in m[2]), None)
            options = list(dict.fromkeys(o.strip() for o in m[2].split(sign) if o.strip())) if sign else []
            if len(options) < 2 or len(options) > (10 if sign == "<" else 255):
                raise Failed("between [ ] go two or more answers: [billing, bug, other], or up to 10 levels: [low < medium < high]")
            q = {"type": "score", "criteria": options} if sign == "<" else {"type": "choice", "criteria": {o: o for o in options}}
            q["instructions"] = m[1] or "Which one fits?"
        questions[f"q{i}"], words[f"q{i}"] = q, m[1] if m else line
    return questions, words, text


def bar(name, p, wide):
    p = max(0.0, min(1.0, p))
    return f"  {name:<{wide}} {round(100 * p):>3} %  " + "█" * round(20 * p)


def show(answer):
    """-> the answer in words, and a bar per possible answer."""
    kind = answer.get("type")
    if kind == "noul" and number(answer.get("noul")):
        p = answer["noul"]
        return ("yes" if p >= .5 else "no") + f", {round(100 * max(p, 1 - p))} % sure", [bar("yes", p, 3), bar("no", 1 - p, 3)]
    chances = {str(k): v for k, v in (answer.get("probabilities") or {}).items() if number(v)}
    legend = {str(k): clean(str(v)) for k, v in (answer.get("legend") or {}).items()}
    names = {k: legend.get(k, clean(k)) for k in chances}
    wide = min(40, max([len(n) for n in names.values()] or [0]))
    sure = f", confidence {round(100 * answer['confidence'])} %" if number(answer.get("confidence")) else ""
    if kind == "choice" and answer.get("choice"):
        order = sorted(chances, key=lambda k: -chances[k])[:12]
        return clean(str(answer["choice"])) + sure, [bar(names[k], chances[k], wide) for k in order]
    if kind == "score" and number(answer.get("score")):
        level = legend.get(str(round(answer["score"])), "")
        top = len(legend) - 1 if legend else 0
        return f"{level or 'level'} ({answer['score']:.1f} on 0 to {top}){sure}", [bar(names[k], chances[k], wide) for k in chances]
    raise Failed("TypeSafe sent an answer this tab does not know")


def ask(request, text="", model=""):
    key = get_key()
    if not key:
        raise Failed("Jev has no API key yet: click ▷ Jev in a tab")
    questions, words, text = parse(request, text)
    r = call("/v1/systemone", key, {"model": model or "jev-latest", "state": text, "questions": questions})
    answers = r.get("answers") if isinstance(r, dict) else None
    out = []
    for name in questions:
        if not isinstance((answers or {}).get(name), dict):
            raise Failed("TypeSafe sent no answer to: " + one_line(words[name], 120))
        said, bars = show(answers[name])
        out.append("\n".join(([one_line(words[name], 200)] if len(questions) > 1 else []) + [said] + bars))
    used = (r.get("usage") or {}).get("input_tokens")
    return {"text": "\n\n".join(out), "state": text, "lines": [],
            "use": f"{clean(str(r.get('model') or 'Jev'))} · your API key" + (f" · {used} tokens" if number(used) else "")}


class Tab:
    name = "Jev"
    prompt = "\x01" + P + B + "\x02⬡ \x01" + N + "\x02"
    help = """  Is this customer angry? :: the text                       yes or no
  What is it about? [billing, bug, other] :: the text       one of these
  How urgent is it? [can wait < this week < today] :: ...   a level, lowest first
  Another question without :: is about the same text. Several questions at once: one per line before ::

  /new             forget the text
  /model [NAME]    another Jev model; without a name: the list
  /login           save another API key
  /usage           where TypeSafe shows what you spent
  /quit            back to the shell (Ctrl-D too); Ctrl-C stops an answer"""

    def __init__(self):
        self.text, model = "", webchat.setting("jev.model")
        self.model = model if WORD.fullmatch(model) else ""

    def screen(self):
        print(f"\n {P}{B}⬡ Jev{N}  {G}quick decisions about a text, by TypeSafe AI · /help{N}\n")
        print("\x1b[?7l" + webchat.logo("jev", lambda x, y: PINK).rstrip("\n") + "\x1b[?7h\n")
        note("Ask a question, then :: and the text:", B)
        for line in ("Is this customer angry? :: I was charged twice!", "What is it about? [billing, bug, other] :: ..."):
            note(line, G)
        print()

    def set_up(self):
        key = get_key()
        if key:
            models(key)
        else:
            save_key()
            print()

    def command(self, word, arg):
        if word == "/new":
            self.text = ""
            print(f"  {G}Text forgotten.{N}")
        elif word == "/login":
            save_key()
        elif word == "/usage":
            note("TypeSafe shows it at https://console.typesafe.ai", G)
        elif word == "/model" and WORD.fullmatch(arg):
            self.model = arg
            print(f"  {G}Model {arg}.{N}")
        elif word == "/model":
            listed = models(get_key())
            rows = listed.get("data") or listed.get("models") if isinstance(listed, dict) else listed
            names = [r if isinstance(r, str) else (r.get("id") or r.get("name")) for r in rows or [] if isinstance(r, (str, dict))]
            print("\n".join("  " + one_line(str(n), 80) for n in names if n) or "  jev-latest\n  jev-preview")
        else:
            return False
        return True

    def ask(self, request, board, on_text, on_step):
        a = ask(request, self.text, self.model)
        self.text = a["state"]
        on_text(a["text"])
        return a


def cmd_ask(argv):
    _, request = webchat.words(argv)
    a = ask(request, model=webchat.setting("jev.model"))
    print(a["text"] + "\n\n" + a["use"])


def cmd_status(_):
    key = get_key()
    if not key:
        raise Failed("no API key yet: click ▷ Jev in a tab")
    models(key)
    print("TypeSafe accepts the API key")


if __name__ == "__main__":
    webchat.main("jev", __doc__, {"": lambda _: webchat.chat(Tab()), "chat": lambda _: webchat.chat(Tab()), "ask": cmd_ask, "status": cmd_status})
