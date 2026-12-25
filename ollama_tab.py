#!/usr/bin/python3 -I
"""A model that runs on this Mac, in a tab and as a helper for Claude and ChatGPT: nothing you ask leaves the Mac. No account, no key.

  ollama_tab.py                              chat (what ▷ Ollama starts); /help lists its commands
  ollama_tab.py ask [--model M] [question]   one question (or on stdin); exit 1 on failure
  ollama_tab.py status                       is Ollama installed, with a model?
  ollama_tab.py --as deepseek ...            the same three as DeepSeek: its small model, on this Mac too

The models run in Ollama. Ollama also sells models in its own cloud, so this chat does not trust a setting alone:
  - it starts an Ollama of its own, that no program outside this Mac can reach, with the cloud switched off (OLLAMA_NO_CLOUD);
  - macOS refuses that Ollama and everything it starts any connection that leaves this Mac (LOCK);
  - a cloud model (remote_host in Ollama's list) is refused, and so is an address that is not this Mac.
Only a download may use the internet. It runs in a second Ollama that never sees a question.
Conversations live in the tab only; this chat writes none to disk (agent.py keeps the questions and answers of helpers, in state/agents).
An Ollama you started yourself is neither used nor stopped.
"""
import contextlib
import fcntl
import glob
import http.client
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import webchat  # noqa: E402
from webchat import B, G, N, Failed, clean, note, one_line  # noqa: E402

INSTALLER = "https://ollama.com/install.sh"
GREEN = "\x1b[38;2;126;196;150m"
# tag, shown name, download in GB (ollama.com/library, December 2026), tokens it reads at once, reasons first?, what it is good for
MODELS = (("qwen3.5:4b-q4_K_M", "Qwen 3.5 4B", 3.3, 16384, False, "good French and English, the lightest on memory"),
          ("ministral-3:8b", "Ministral 3 8B", 6.0, 8192, False, "by Mistral, bigger: slower, needs the most memory"),
          ("deepseek-r1:8b", "DeepSeek-R1 8B", 5.2, 8192, True, "DeepSeek, on this Mac: reasons first, so the slowest"))
LOOKS = {"ollama": {"name": "Ollama", "mark": "⌂", "rgb": "255;255;255", "hello": "Hello",
                    "says": ("Nothing you type here leaves this Mac.",), "head": "models on this Mac"},
         "deepseek": {"name": "DeepSeek", "mark": "≈", "rgb": "77;107;254", "hello": "Hi, I'm DeepSeek.",
                      "says": ("A small DeepSeek model, running on this Mac.", "Nothing goes to DeepSeek."), "head": "on this Mac"}}
KEEP = "2m"                 # how long a model stays in memory after an answer
ANSWER = (1536, 4096)       # tokens: always left free for an answer, and the longest one (a small model can go round in circles)
NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._/:-]{0,120}")
# "local ip" only for incoming: on network-outbound or network* it would let every connection out
LOCK = ('(version 1)(allow default)(deny network*)(allow network-bind network-inbound (local ip "localhost:*"))'
        '(allow network-outbound (remote ip "localhost:*"))')
SYSTEM = ("You run on the user's own Mac, without internet: you cannot search the web or open links and files, and you know nothing newer "
          "than your training. Say so when a question needs it. Answer in the language of the question, in plain text for a terminal. Today is {}.")


class TooLong(Failed):
    pass


# ---- Ollama's program, and the one or two of them we run
def cli():
    """Its full path, or ''. MT_OLLAMA_BIN: another copy (tests)."""
    other = os.environ.get("MT_OLLAMA_BIN")
    for path in [other] if other else ["/Applications/Ollama.app/Contents/Resources/ollama", "/usr/local/bin/ollama", "/opt/homebrew/bin/ollama"]:
        if os.access(path, os.X_OK):
            return path
    return "" if other else shutil.which("ollama") or ""


def this_mac(url):
    """MT_OLLAMA_URL -> (host, port). Raises Failed unless it is this Mac."""
    try:
        u = urllib.parse.urlsplit(url)
        host = {"localhost": "127.0.0.1", "127.0.0.1": "127.0.0.1", "::1": "::1"}.get(u.hostname)
        if u.scheme == "http" and host and u.port and "@" not in u.netloc:
            return host, u.port
    except ValueError:
        pass
    raise Failed("refused: that Ollama address is not this Mac, and questions must not leave it")


def folder():
    d = os.path.join(os.path.realpath(os.environ.get("MT_STATE") or os.path.expanduser("~/.config/tmux-board/state")), "ollama")
    os.makedirs(d, mode=0o700, exist_ok=True)
    return d


def held(path):
    """Does a running program hold this lock?"""
    with open(path, "a") as f:
        try:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return False
        except OSError:
            return True


class Server:
    """Our Ollama, shared by our tabs: the first one starts it (keep, below), it stops when the last one closes or crashes.
    kind: "answers" (cannot leave this Mac) or "download". MT_OLLAMA_URL: one that already runs on this Mac, used as it is (tests)."""

    def __init__(self, kind="answers"):
        self.kind, self.users, self.at = kind, None, None

    def __enter__(self):
        self.start()
        return self

    def __exit__(self, *_):
        if self.users:
            self.users.close()
            self.users = None

    def start(self):
        if os.environ.get("MT_OLLAMA_URL"):
            self.at = this_mac(os.environ["MT_OLLAMA_URL"])
        else:
            self.own()
        try:
            off = (self.get("/api/status").get("cloud") or {}).get("disabled") is True
        except Failed:
            off = False
        if not off:
            raise Failed("refused: this Ollama does not say that its cloud is switched off. Update Ollama (ollama.com/download), then try again")

    def own(self):
        base = os.path.join(folder(), self.kind)
        if not self.users:
            self.users = open(base + ".users", "a")
            fcntl.flock(self.users, fcntl.LOCK_SH)       # every tab holds it; the keeper waits until nobody does
        with open(base + ".start", "a") as gate:
            fcntl.flock(gate, fcntl.LOCK_EX)
            keeper = None
            for _ in range(300):
                info = read_json(base + ".json")
                if held(base + ".keeper"):
                    self.at = ("127.0.0.1", info["port"]) if info else None
                    if self.at and self.answers():
                        return
                elif not keeper:
                    leftover(info, base + ".json")
                    keeper = subprocess.Popen([sys.executable, "-I", os.path.realpath(__file__), "keep", self.kind], start_new_session=True,
                                              stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                elif keeper.poll() is not None:
                    break
                time.sleep(0.1)
        raise Failed("Ollama does not start; `ollama serve` in a terminal says why")

    def answers(self):
        try:
            return bool(self.get("/api/version", 5))
        except Failed:
            return False

    def request(self, method, path, body, wait):
        # http.client: straight to this Mac, never through a proxy set in the shell or in macOS (urllib would use it)
        c = http.client.HTTPConnection(*self.at, timeout=wait)
        try:
            c.request(method, path, None if body is None else json.dumps(body), {"Content-Type": "application/json"})
            r = c.getresponse()
            if r.status != 200:
                raise wrong(r.read(100000))
            for line in r:
                if line.strip():
                    ev = json.loads(line)
                    if not isinstance(ev, dict):
                        raise ValueError
                    if ev.get("error"):
                        raise wrong(line)
                    yield ev
        except (OSError, http.client.HTTPException, ValueError):
            raise Failed("Ollama stopped before it was done; try again")
        finally:
            c.close()       # closing is also how Ollama learns that Ctrl-C was pressed

    def get(self, path, wait=30):
        for ev in self.request("GET", path, None, wait):
            return ev
        raise Failed("Ollama gave no answer")

    def post(self, path, body):
        return contextlib.closing(self.request("POST", path, body, 900))

    def models(self):
        """The models that chat on this Mac: {name: its line in Ollama's list}. Cloud models are left out."""
        found = {}
        for m in self.get("/api/tags").get("models") or []:
            if isinstance(m, dict) and NAME.fullmatch(str(m.get("name"))) and not cloud(m) and "completion" in (m.get("capabilities") or ["completion"]):
                found[m["name"]] = m
        return found


def cloud(m):
    """Ollama marks a cloud model with remote_host and remote_model; its name ends in :cloud or -cloud."""
    return bool(m.get("remote_host") or m.get("remote_model") or re.search(r"[:-]cloud$", str(m.get("name") or m.get("model") or ""), re.I))


def wrong(raw):
    """Ollama's error, as one line for the user."""
    try:
        why = one_line(json.loads(raw)["error"], 300)
    except (ValueError, KeyError, TypeError):
        why = "Ollama answered with an error"
    if re.search("context length|context size", why, re.I):
        return TooLong("that is more text than this model can read at once")
    if re.search("memory|resource", why, re.I):
        return Failed("not enough free memory on this Mac for this model right now. Close some apps, or choose a smaller one with /model")
    if re.search("no such host|dial tcp|timeout|connection re", why, re.I):
        return Failed("the download needs the internet, and Ollama's site does not answer")
    return Failed(why)


def read_json(path):
    try:
        with open(path) as f:
            info = json.load(f)
        return info if isinstance(info, dict) and isinstance(info.get("port"), int) and isinstance(info.get("pid"), int) else None
    except (OSError, ValueError):
        return None


def leftover(info, note_of):
    """An Ollama of ours whose keeper was killed: stop it. Never another one: the process must be exactly the one we noted."""
    if info:
        r = subprocess.run(["/bin/ps", "-o", "command=", "-p", str(info["pid"])], capture_output=True, text=True)
        if info.get("exe") and r.stdout.strip().endswith(f"{info['exe']} serve"):
            with contextlib.suppress(OSError):
                os.kill(info["pid"], signal.SIGTERM)
        with contextlib.suppress(OSError):
            os.remove(note_of)


def keep(argv):
    """A small program beside the tabs: runs one Ollama until no tab uses it any more."""
    if argv not in (["answers"], ["download"]) or not cli():
        raise Failed("this is started by the chat itself")
    kind = argv[0]
    base = os.path.join(folder(), kind)
    guard = open(base + ".keeper", "a")
    fcntl.flock(guard, fcntl.LOCK_EX)
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    env = {"PATH": "/usr/bin:/bin", "OLLAMA_HOST": f"127.0.0.1:{port}", "OLLAMA_NO_CLOUD": "1", "OLLAMA_NOHISTORY": "1",
           "OLLAMA_KV_CACHE_DISK_SIZE": "0",        # Ollama can keep conversations on disk to be faster: not here
           "OLLAMA_NOPRUNE": "1",                   # another Ollama may be downloading into the same folder
           "OLLAMA_KEEP_ALIVE": KEEP, "OLLAMA_MAX_LOADED_MODELS": "1", "OLLAMA_NUM_PARALLEL": "1"}
    for key in ("HOME", "TMPDIR", "OLLAMA_MODELS") + (("HTTPS_PROXY", "https_proxy", "NO_PROXY", "no_proxy") if kind == "download" else ()):
        if os.environ.get(key):
            env[key] = os.environ[key]
    lock = ["/usr/bin/sandbox-exec", "-p", LOCK] if kind == "answers" else []
    # its log goes nowhere: it is not needed, and must never hold a question
    proc = subprocess.Popen(lock + [cli(), "serve"], env=env, cwd="/", start_new_session=True,
                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def ended():
        proc.wait()
        with contextlib.suppress(OSError):
            os.killpg(proc.pid, signal.SIGKILL)      # a model's process that outlived it
        with contextlib.suppress(OSError):
            os.remove(base + ".json")
        os._exit(0)
    end = threading.Thread(target=ended, daemon=True)
    end.start()
    try:
        with open(base + ".tmp", "w") as f:
            json.dump({"port": port, "pid": proc.pid, "exe": cli()}, f)
        os.replace(base + ".tmp", base + ".json")
        with open(base + ".users", "a") as users:
            fcntl.flock(users, fcntl.LOCK_EX)
            time.sleep(1 if kind == "download" else 0)       # after Ctrl-C: time to note how far the download is (see unstick)
            proc.terminate()     # Ollama then stops the model's own process and frees its memory
            end.join(8)          # ended() leaves the program; until then a new tab waits
    finally:
        proc.kill()
        end.join()


# ---- what the user does
def enter(text):
    """Says what Enter does, then waits for it. The text is not the prompt of input(): a long one breaks up in a narrow tab."""
    print()
    note(text)
    return input("\x01" + B + "\x02  ⏎ \x01" + N + "\x02").strip()


def install():
    note("Ollama is the free program that runs AI models on this Mac. No account, no key.")
    note("It is not on this Mac yet: a download of about 240 MB from ollama.com, 740 MB once it is in Applications. The model comes after, as a second step.")
    note("It may ask for your Mac password, only to add the `ollama` command to the Terminal; this tab does not need that.")
    enter("Enter = install it now · Ctrl-C = not now")
    if subprocess.run(["/usr/bin/pgrep", "-x", "Ollama"], capture_output=True).returncode == 0 and not os.environ.get("MT_OLLAMA_INSTALLER"):
        raise Failed("the Ollama app is already running from somewhere else; move it to Applications")     # the installer would stop it
    with tempfile.TemporaryDirectory() as d:
        script = os.environ.get("MT_OLLAMA_INSTALLER") or os.path.join(d, "install.sh")
        if not os.environ.get("MT_OLLAMA_INSTALLER") and subprocess.run(
                ["/usr/bin/curl", "--proto", "=https", "-fsSL", "--max-time", "60", INSTALLER, "-o", script]).returncode:
            raise Failed("the installer could not be downloaded")
        subprocess.run(["/bin/sh", script], env=dict(os.environ, OLLAMA_NO_START="1"))     # or its app would open now and at every login
    if not cli():
        raise Failed("the installation did not finish")


def known(tag):
    return next((m for m in MODELS if m[0] == tag), (tag, tag, 0, 8192, False, ""))


def store():
    return os.environ.get("OLLAMA_MODELS") or os.path.expanduser("~/.ollama/models")


def unstick():
    """An Ollama stopped at a bad moment leaves an empty note of how far a download was, and can then never go on with it: forget that download."""
    broken = {p.rsplit("-partial-", 1)[0] for p in glob.glob(os.path.join(glob.escape(store()), "blobs", "*-partial-*")) if not os.path.getsize(p)}
    for blob in broken:
        for p in glob.glob(glob.escape(blob) + "-partial*"):
            os.remove(p)
    return bool(broken)


def download(tag):
    try:
        pull(tag)
    except Failed as e:
        if not re.search("EOF|JSON", str(e)) or not unstick():
            raise
        pull(tag)


def pull(tag):
    shown, size = known(tag)[1:3]
    if shutil.disk_usage(os.path.expanduser("~") if not os.path.isdir(store()) else store()).free < (size + 5) * 1e9:
        raise Failed(f"not enough free disk space for {shown} ({size} GB)")
    layers, begun = {}, time.time()
    print()
    try:
        with Server("download") as server, server.post("/api/pull", {"model": tag}) as events:
            for ev in events:
                if ev.get("digest") and ev.get("total"):
                    layers[ev["digest"]] = (ev.get("completed") or 0, ev["total"])
                    got, total = (sum(x) / 1e9 for x in zip(*layers.values()))
                    speed = f" · {got * 1000 / (time.time() - begun):.0f} MB/s" if time.time() - begun > 2 else ""
                    print(f"\r  {G}{shown}: {got:.1f} of {max(size, total):.1f} GB{speed}{N}\x1b[K", end="", flush=True)
                if ev.get("status") == "success":
                    return
        raise Failed("the download did not finish; choose it again and it goes on where it was")
    finally:
        print("\n")


def ask(server, model, messages, think=None, on_text=None, on_step=None):
    """-> {text, left_out: did the start of the conversation no longer fit?, cut: was the answer too long?}. Raises Failed."""
    here = server.models().get(model)
    if not here:
        raise Failed(f"{one_line(model, 60)} does not run on this Mac; /model shows what does")
    ctx, messages, left_out = known(model)[3], list(messages), False

    def size():      # tokens, on the safe side for French and English
        return sum(len(m["content"]) for m in messages) // 3 + 200
    while size() > ctx - ANSWER[0]:
        if len(messages) < 3:
            raise TooLong(f"that is more text than this model can read at once here (about {(ctx - ANSWER[0]) // 200 * 100} words)")
        messages, left_out = messages[2:], True
    body = {"model": model, "keep_alive": KEEP, "truncate": False, "shift": False,
            "messages": [{"role": "system", "content": SYSTEM.format(time.strftime("%d %B %Y"))}] + messages,
            "options": {"num_ctx": ctx, "num_predict": min(ANSWER[1], ctx - size())}}
    if "thinking" in (here.get("capabilities") or []):
        body["think"] = known(model)[4] if think is None else think
    text, told, last = "", 0, {}
    with server.post("/api/chat", body) as events:
        for ev in events:
            if ev.get("remote_host") or ev.get("remote_model"):
                raise Failed("stopped: this answer did not come from this Mac")
            m = ev.get("message") or {}
            if m.get("thinking") and not text and on_step and time.time() - told > 30:
                on_step("still reasoning" if told else "reasoning first (not shown; /think off skips it)")
                told = time.time()
            bit = clean(m.get("content") or "")
            bit = bit if text else bit.lstrip()
            if bit:
                text += bit
                if on_text:
                    on_text(bit)
            if ev.get("done"):
                last = ev
    if not last:
        raise Failed("Ollama stopped before the answer was complete; try again")
    cut = last.get("done_reason") == "length"
    if not text.strip():
        raise Failed("it reasoned for too long and gave no answer. Ask something narrower, or type /think off" if cut else "the model gave an empty answer")
    return {"text": text.strip(), "left_out": left_out, "cut": cut}


def last_used(new=""):
    """The model chosen last, so that the next tab opens with it."""
    path = os.path.join(folder(), "model")
    try:
        if new:
            with open(path, "w") as f:
                f.write(new)
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ""


def pick(there, fixed=""):
    """The model to use of those on this Mac, or ''."""
    return next((m for m in ([fixed] if fixed else [last_used()] + [m[0] for m in MODELS] + sorted(there)) if m in there), "")


class Tab:
    help = """  /new             forget this conversation, start another
  /model [N]       the models, with their sizes; with a number or a name: use that one
  /think on|off    reason before answering: slower, better for hard questions (not every model can)
  /quit            back to the shell (Ctrl-D too); Ctrl-C stops an answer"""

    def __init__(self, look):
        self.look, self.name = LOOKS[look], LOOKS[look]["name"]
        self.logo, self.fixed = look, MODELS[2][0] if look == "deepseek" else ""
        self.colour = f"\x1b[38;2;{self.look['rgb']}m"
        self.prompt = "\x01" + self.colour + B + "\x02" + self.look["mark"] + " \x01" + N + "\x02"
        self.server, self.model, self.think, self.messages = Server(), "", None, []

    def screen(self):
        print(f"\n {self.colour}{B}{self.look['mark']} {self.name}{N}  {G}{self.look['head']} · /help{N}\n")
        art = webchat.logo(self.logo, lambda x, y: self.look["rgb"])
        wide = shutil.get_terminal_size().columns
        if art:
            print("\x1b[?7l" + art.rstrip("\n") + "\n\n" + "\n".join(
                " " * max(0, (wide - len(line)) // 2) + how + line + N for line, how in
                [(self.look["hello"], self.colour + B)] + [(s, GREEN) for s in self.look["says"]]) + "\n\x1b[?7h")
        else:
            for line in self.look["says"]:
                note(line, GREEN)
            print()

    def set_up(self):
        if not cli() and not os.environ.get("MT_OLLAMA_URL"):
            install()
        self.server.start()
        there = self.server.models()
        self.model = pick(there, self.fixed)
        if self.model:
            return
        if self.fixed:
            self.use(self.fixed)
            return
        note("Choose the model that will answer you. It is downloaded once from ollama.com, then works without internet.")
        rows = self.table(there)
        while not self.model:
            n = enter("Enter = download 1 · 2 or 3, then Enter = that one · Ctrl-C = not now") or "1"
            if n.isdigit() and 0 < int(n) <= len(rows):
                self.use(rows[int(n) - 1], asked=True)

    def table(self, there):
        """Prints the numbered models -> their tags."""
        rows = [m[0] for m in MODELS] + sorted(set(there) - {m[0] for m in MODELS})
        print()
        for i, tag in enumerate(rows, 1):
            shown, size, what = known(tag)[1], known(tag)[2] or (there[tag].get("size") or 0) / 1e9, known(tag)[5]
            state = "in use" if tag == self.model else "on this Mac" if tag in there else "to download"
            print(f"  {B}{i}{N}  {one_line(shown, 40):<16} {size:>4.1f} GB  {G}{state}{N}")
            if what:
                note("   " + what, G)
        print()
        note("In memory a model takes about its size plus 1 GB, while it answers and for 2 minutes after.", G)
        return rows

    def use(self, tag, asked=False):
        if tag not in self.server.models():
            if not any(tag == m[0] for m in MODELS):
                raise Failed(f"{one_line(tag, 60)} is not a model on this Mac; /model shows the choice")
            if not asked:
                note(f"{known(tag)[1]} is not on this Mac yet: a download of {known(tag)[2]} GB from ollama.com, once.")
                enter("Enter = download it now · Ctrl-C = not now")
            download(tag)
            if tag not in self.server.models():
                raise Failed("the downloaded model does not run on this Mac")
        self.model = tag
        if not self.fixed:
            last_used(tag)
        print(f"  {G}{known(tag)[1]} answers here now.{N}\n")

    def command(self, word, arg):
        if word == "/new":
            self.messages = []
            print(f"  {G}New conversation.{N}")
        elif word == "/think" and arg in ("on", "off"):
            self.think = arg == "on"
            print(f"  {G}Reasoning first: {arg}.{N}")
        elif word == "/model" and self.fixed:
            note(f"This tab always uses {known(self.fixed)[1]}. Other models: ▷ Ollama.", G)
        elif word == "/model":
            self.server.start()
            if not arg:
                self.table(self.server.models())
                print(f"  {G}/model and a number uses that one.{N}\n")
                return True
            rows = [m[0] for m in MODELS] + sorted(set(self.server.models()) - {m[0] for m in MODELS})
            self.use(rows[int(arg) - 1] if arg.isdigit() and 0 < int(arg) <= len(rows) else arg)
        else:
            return False
        return True

    def ask(self, question, board, on_text, on_step):
        print(f"  {G}… thinking (Ctrl-C stops){N}", flush=True)
        self.server.start()
        now = self.messages + [{"role": "user", "content": question}]
        a = ask(self.server, self.model, now, self.think, on_text, on_step)
        self.messages = now + [{"role": "assistant", "content": a["text"]}]
        lines = ["The start of this conversation no longer fits and was left out. /new starts afresh."] if a["left_out"] else []
        lines += ["The answer was cut at its longest. Type: continue"] if a["cut"] else []
        # the board writes the last line of an answer to disk (its bar, the Mac notification): not from this tab
        return {"text": "Answer ready", "lines": lines, "use": f"{known(self.model)[1]} · answered on this Mac, nothing sent"}


def cmd_ask(argv, look):
    got, question = webchat.words(argv, "--model")
    if not cli() and not os.environ.get("MT_OLLAMA_URL"):
        raise Failed(f"Ollama is not on this Mac yet: click ▷ {LOOKS[look]['name']} in a tab")
    with Server() as server:
        model = MODELS[2][0] if look == "deepseek" else got["--model"] or pick(server.models())
        if not pick(server.models(), model):
            raise Failed(f"no model on this Mac yet: click ▷ {LOOKS[look]['name']} in a tab" if look == "deepseek" or not model else
                         f"{one_line(model, 60)} does not run on this Mac")
        a = ask(server, model, [{"role": "user", "content": question}])
    print(a["text"] + ("\n[cut at its longest]" if a["cut"] else "") + f"\n\n{known(model)[1]} · answered on this Mac, nothing sent")


def cmd_status(_, look):
    if not cli() and not os.environ.get("MT_OLLAMA_URL"):
        raise Failed(f"Ollama is not on this Mac yet: click ▷ {LOOKS[look]['name']} in a tab")
    with Server() as server:
        model = pick(server.models(), MODELS[2][0] if look == "deepseek" else "")
    if not model:
        raise Failed(f"no model on this Mac yet: click ▷ {LOOKS[look]['name']} in a tab")
    print(f"ready: {known(model)[1]}, on this Mac")


def main():
    look, at = "ollama", next((i for i in (1, 2) if sys.argv[i:i + 1] == ["--as"]), 0)      # before or after the command
    if at:
        look = (sys.argv[at + 1:at + 2] or [""])[0]
        del sys.argv[at:at + 2]
    if look not in LOOKS:
        sys.exit(f"--as is one of: {', '.join(LOOKS)}")

    def talk(_):
        webchat.chat(Tab(look))
    webchat.main(look, __doc__, {"": talk, "chat": talk, "ask": lambda a: cmd_ask(a, look), "status": lambda a: cmd_status(a, look), "keep": keep})


if __name__ == "__main__":
    main()
