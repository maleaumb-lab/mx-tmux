#!/usr/bin/python3 -I
"""Hand a task to another model (Claude Code, ChatGPT/Codex, Perplexity) and bring its answer back.

  agent.py run <claude|codex|perplexity|antigravity|mistral|grok|ollama|deepseek|jev> [options] [brief]   brief as argument, or on stdin
      --dir DIR        folder the helper works in (default: current folder)
      --name TEXT      short label shown on the dashboard
      --mode MODE      auto (default: acts alone, each risky action goes through the model's own
                       automatic safety review) | read (read-only) | full (no checks at all)
      --bg             return at once; the answer is typed into the tab that started the helper
                       as soon as that tab is idle (use this from a Codex tab)
      --notify         macOS notification when the helper ends
      --effort LEVEL   questions only: Perplexity, Antigravity, Mistral, Grok (default: settings perplexity.effort and gemini.effort, else the account's)
      --timeout MIN    stop the helper after MIN minutes (default 60)
  agent.py wait <id>      block until the helper ends, print its answer
  agent.py result <id>    print the answer (or the current status)
  agent.py list           helpers of the last 24 h
  agent.py stop <id>      stop a running helper
  agent.py rows           dashboard rows (used by dashboard.sh)

Without --bg, `run` blocks and prints the answer: Claude Code runs it as a background command and is
woken up with the answer when it exits. Each helper runs in its own detached tmux session
`agent-<id>` (watch it: tmux attach -t agent-<id>), outside the caller's sandbox, and never touches
the caller's tab state. Perplexity answers a question from the web (pplx.py): it gets the brief as written, sees no files
and runs nothing, so --dir and --mode change nothing for it. Everything is kept in state/agents/<id>/ (brief.md, result.md, log, meta.json).
"""
import json
import os
import re
import shlex
import subprocess
import sys
import time
import uuid

HERE = os.path.dirname(os.path.realpath(__file__))
SELF = os.path.join(HERE, "agent.py")
NAMES = {"claude": "Claude", "codex": "ChatGPT", "perplexity": "Perplexity", "gemini": "Antigravity", "mistral": "Mistral", "grok": "Grok",
         "ollama": "Ollama", "deepseek": "DeepSeek", "jev": "Jev"}
SEARCH = ("perplexity", "gemini", "mistral", "grok", "ollama", "deepseek", "jev")      # they answer a question; they see no files and do no work here
EFFORT = re.compile(r"[a-z][a-z0-9_-]{0,20}")
MAX_DEPTH = 3
PASTE_MAX = 6000


def state_dir():
    # real path: ~/.config/tmux-board is a symlink, and codex refuses to write its answer through one
    return os.path.realpath(os.environ.get("MT_STATE") or os.path.expanduser("~/.config/tmux-board/state"))


def agents_dir():
    return os.path.join(state_dir(), "agents")


def run_dir(aid):
    safe = "".join(c for c in aid if c.isalnum())
    return os.path.join(agents_dir(), safe)


def read_meta(aid):
    try:
        with open(os.path.join(run_dir(aid), "meta.json")) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def write_meta(meta):
    path = os.path.join(run_dir(meta["id"]), "meta.json")
    tmp = f"{path}.{os.getpid()}"      # its own name: the helper and the one who waits for it can write at the same moment
    with open(tmp, "w") as f:
        json.dump(meta, f, indent=1)
    os.replace(tmp, path)


def tmux(*args, socket=None):
    cmd = ["tmux"] + (["-S", socket] if socket else []) + list(args)
    return subprocess.run(cmd, capture_output=True, text=True)


def binary(llm):
    r = subprocess.run([os.path.join(HERE, "llm.sh"), "bin", llm], capture_output=True, text=True)
    path = r.stdout.strip()
    return path if r.returncode == 0 and os.access(path, os.X_OK) else None


def alive(meta):
    if meta.get("status") != "running":
        return False
    return tmux("has-session", "-t", "=" + meta["session"], socket=meta.get("socket")).returncode == 0


def wrap(meta, brief):
    if meta["llm"] in SEARCH:            # a question: the rules for a working agent would only mislead it
        links = "\nSearch the web where facts matter, and end with the links you used.\n" if meta["llm"] in ("gemini", "mistral", "grok") else "\n"
        return brief + links
    who = NAMES.get(meta.get("parent_llm"), "another agent")
    where = f" (tab {meta['parent_label']})" if meta.get("parent_label") else ""
    other = "codex" if meta["llm"] == "claude" else "claude"
    return f"""You are a helper agent started by {who}{where} through the MultitaskTmux board. Nobody watches this
session and nobody can answer questions: decide yourself, and say in your answer what you assumed.

Rules:
- Follow the brief below completely, in its order, including every closing step it asks for
  (notify someone, start another agent, deploy, write a file...). A step you could not do must be
  named in your answer with the reason. Never claim a step you did not run.
- Your final message is handed word for word to the agent that started you. Make it a complete,
  self-contained answer: what you did, the result, files changed (full paths), what you verified and
  how, and what is still open.
- To hand part of the work to another agent, run (it blocks until that agent answers, so give the
  command a long timeout):
    {shlex.quote(SELF)} run {other}|{meta['llm']} --dir <folder> "<brief>"

Brief:
{brief}
"""


def cmd_run(argv):
    if argv and argv[0] == "antigravity":
        argv[0] = "gemini"           # its id on the board; Antigravity is the name people see
    if not argv or argv[0] not in NAMES:
        sys.exit("usage: agent.py run <claude|codex|perplexity|antigravity|mistral|grok|ollama|deepseek|jev> [--effort LEVEL] [--dir D] [--name N] [--mode auto|read|full] [--bg] [--notify] [--timeout MIN] [brief]")
    llm, argv = argv[0], argv[1:]
    opt = {"dir": os.getcwd(), "name": "", "mode": "auto", "bg": False, "notify": False, "timeout": 60, "effort": ""}
    words = []
    while argv:
        a = argv.pop(0)
        if a in ("--dir", "--name", "--mode", "--timeout", "--effort") and argv:
            opt[a[2:]] = argv.pop(0)
        elif a in ("--bg", "--notify"):
            opt[a[2:]] = True
        elif a == "--":
            words += argv
            break
        else:
            words.append(a)
    brief = " ".join(words).strip()
    if not brief or brief == "-":
        brief = sys.stdin.read().strip()
    if not brief:
        sys.exit("agent: empty brief")
    if opt["mode"] not in ("auto", "read", "full"):
        sys.exit("agent: --mode is auto, read or full")
    if opt["effort"] and (llm not in ("perplexity", "gemini", "mistral", "grok") or not EFFORT.fullmatch(opt["effort"])):
        sys.exit("agent: --effort is for perplexity, antigravity, mistral and grok, one word")
    try:
        opt["timeout"] = max(1, int(opt["timeout"]))
    except ValueError:
        sys.exit("agent: --timeout is a number of minutes")
    opt["dir"] = os.path.abspath(os.path.expanduser(opt["dir"]))
    if not os.path.isdir(opt["dir"]):
        sys.exit(f"agent: no such folder: {opt['dir']}")
    depth = int(os.environ.get("MT_AGENT_DEPTH", "0") or 0)
    if depth >= MAX_DEPTH:
        sys.exit(f"agent: helpers are already {depth} levels deep; do this part yourself")
    exe = binary(llm)
    if not exe:
        sys.exit(f"agent: {llm} executable not found")

    aid = uuid.uuid4().hex[:6]
    os.makedirs(run_dir(aid), exist_ok=True)
    pane = os.environ.get("TMUX_PANE", "")
    label = parent_llm = socket = ""
    if pane:
        r = tmux("display", "-p", "-t", pane, "#{@label}|#{@llm}|#{pane_current_command}|#{socket_path}")
        if r.returncode == 0:
            label, parent_llm, cmd, socket = (r.stdout.strip().split("|") + ["", "", "", ""])[:4]
            if parent_llm not in NAMES:
                parent_llm = "codex" if cmd == "codex" else "claude" if cmd == "claude" or cmd[:1].isdigit() else ""
        else:
            pane = ""
    parent_llm = os.environ.get("MT_AGENT_LLM") or parent_llm   # a helper starting a helper
    meta = {
        "id": aid, "llm": llm, "name": opt["name"] or " ".join(brief.split())[:40], "mode": opt["mode"], "effort": opt["effort"],
        "dir": opt["dir"], "exe": exe, "parent_pane": pane, "parent_label": label, "parent_llm": parent_llm,
        "deliver": "pane" if opt["bg"] and pane else "stdout", "notify": opt["notify"],
        "timeout": opt["timeout"], "started": int(time.time()), "status": "running",
        "session": f"agent-{aid}", "socket": socket, "depth": depth + 1,
    }
    with open(os.path.join(run_dir(aid), "brief.md"), "w") as f:
        f.write(brief + "\n")
    with open(os.path.join(run_dir(aid), "prompt.md"), "w") as f:
        f.write(wrap(meta, brief))
    write_meta(meta)
    # the helper lives in its own tmux session: it outlives the caller and never writes the caller's tab state
    env = ["env", "-u", "TMUX_PANE", "-u", "MT_LLM_RUN", f"MT_AGENT={aid}", f"MT_AGENT_DEPTH={depth + 1}",
           f"MT_AGENT_LLM={llm}", f"MT_STATE={state_dir()}"]
    work = " ".join(shlex.quote(x) for x in env + ["/usr/bin/python3", "-I", SELF, "_work", aid])
    r = tmux("new-session", "-d", "-s", meta["session"], "-c", opt["dir"], "-x", "160", "-y", "50", work, socket=socket or None)
    if r.returncode:
        meta.update(status="failed", ended=int(time.time()))
        write_meta(meta)
        sys.exit("agent: could not start the helper session: " + r.stderr.strip())
    if opt["bg"]:
        how = "its answer will be typed into this tab when the tab is idle" if pane else f"read it with: {SELF} wait {aid}"
        print(f"{NAMES[llm]} helper {aid} started in the background; {how}. Finish your turn; do not wait or poll.")
        return
    sys.exit(cmd_wait([aid]))


def child_command(meta):
    exe, mode = meta["exe"], meta["mode"]
    if meta["llm"] in SEARCH:
        return [exe] + (["--as", "deepseek"] if meta["llm"] == "deepseek" else []) + ["ask"] + (["--effort", meta["effort"]] if meta.get("effort") else []) + ["-"]
    if meta["llm"] == "claude":
        perm = {"auto": "auto", "read": "plan", "full": "bypassPermissions"}[mode]
        return [exe, "-p", "--permission-mode", perm, "--output-format", "text"]
    cmd = [exe, "exec", "--skip-git-repo-check", "-C", meta["dir"], "-o", os.path.join(run_dir(meta["id"]), "last.md")]
    cmd += {"auto": ["--approve-for-me"], "read": ["--sandbox", "read-only"],
            "full": ["--dangerously-bypass-approvals-and-sandbox"]}[mode]
    return cmd + ["-"]


def cmd_work(argv):
    """Runs inside the helper's tmux session."""
    meta = read_meta(argv[0])
    if not meta:
        sys.exit(1)
    d = run_dir(meta["id"])
    log = os.path.join(d, "log")
    print(f"MultitaskTmux helper {meta['id']} · {NAMES[meta['llm']]} · {meta['dir']}\nlog: {log}\n", flush=True)
    rc, timed_out = 1, False
    with open(os.path.join(d, "prompt.md")) as stdin, open(log, "w") as out:
        # tee: the session shows the live output, the log keeps it
        proc = subprocess.Popen(child_command(meta), stdin=stdin, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                cwd=meta["dir"], text=True, errors="replace")
        meta["pid"] = proc.pid
        write_meta(meta)
        deadline = time.time() + meta["timeout"] * 60
        import threading

        def pump():
            for line in proc.stdout:
                out.write(line)
                out.flush()
                sys.stdout.write(line)
                sys.stdout.flush()
        t = threading.Thread(target=pump, daemon=True)
        t.start()
        while proc.poll() is None:
            if time.time() > deadline:
                timed_out = True
                proc.terminate()
                try:
                    proc.wait(10)
                except subprocess.TimeoutExpired:
                    proc.kill()
                break
            time.sleep(0.5)
        rc = proc.wait()
        t.join(5)
    answer = ""
    last = os.path.join(d, "last.md")          # codex writes its final message there
    if os.path.exists(last):
        answer = open(last, errors="replace").read().strip()
    if not answer:
        answer = open(log, errors="replace").read().strip()
        if meta["llm"] == "codex":             # no final message: keep the end of the run
            answer = answer[-3000:]
    if timed_out:
        answer = f"[stopped after {meta['timeout']} minutes without finishing]\n" + answer[-3000:]
    ok = rc == 0 and not timed_out and bool(answer)
    with open(os.path.join(d, "result.md"), "w") as f:
        f.write((answer or f"[the helper ended with code {rc} and no answer; see {log}]") + "\n")
    meta = read_meta(meta["id"]) or meta
    stopped = meta.get("status") == "stopped"
    if not stopped:
        meta.update(status="done" if ok else "failed")
    meta.update(rc=rc, ended=int(time.time()))
    write_meta(meta)
    tmux("wait-for", "-S", f"agent-{meta['id']}", socket=meta.get("socket") or None)
    if meta.get("notify"):
        note = f"{NAMES[meta['llm']]} helper {'finished' if ok else 'FAILED'}: {meta['name'][:60]}".replace('"', "'")
        subprocess.run(["osascript", "-e", f'display notification "{note}" with title "MultitaskTmux"'], capture_output=True)
    if meta.get("deliver") == "pane" and not stopped:
        deliver(meta, ok)


def tab_status(pane, socket=None):
    """Can a message be typed into this tab now? -> (status, label)
    gone | shell (the agent has quit) | permission (never typed into) | copy-mode | busy | idle."""
    r = tmux("display", "-p", "-t", pane, "#{pane_id}|#{@state}|#{pane_current_command}|#{pane_in_mode}|#{@label}", socket=socket)
    if r.returncode or not r.stdout.startswith(pane + "|"):
        return "gone", ""
    _, state, cmd, in_mode, label = (r.stdout.strip().split("|") + [""] * 5)[:5]
    note = ""
    try:
        with open(os.path.join(state_dir(), pane.lstrip("%"))) as f:
            note = (f.read().split("|") + ["", "", ""])[2]
    except OSError:
        pass
    if cmd in ("zsh", "bash", "sh", "fish"):
        return "shell", label
    if state == "input" and note.strip() == "permission":
        return "permission", label
    if state not in ("review", "ready", "input"):
        return "busy", label
    return ("copy-mode" if in_mode == "1" else "idle"), label


def paste(pane, socket, buf, text):
    """Type text into a tab as one literal bracketed paste, then Enter. Never goes through a shell."""
    tmux("set-buffer", "-b", buf, text, socket=socket)
    tmux("paste-buffer", "-p", "-d", "-b", buf, "-t", pane, socket=socket)
    time.sleep(0.5)
    tmux("send-keys", "-t", pane, "Enter", socket=socket)


def deliver(meta, ok):
    """Type the answer into the tab that asked, once that tab waits at its prompt."""
    pane, socket = meta["parent_pane"], meta.get("socket") or None
    result = os.path.join(run_dir(meta["id"]), "result.md")
    answer = open(result, errors="replace").read().strip()
    if len(answer) > PASTE_MAX:
        answer = answer[:PASTE_MAX] + f"\n[... cut: full answer in {result}]"
    head = f"[MultitaskTmux] {NAMES[meta['llm']]} helper {meta['id']} ({meta['name']}) {'finished' if ok else 'FAILED'}. Its answer:"
    text = f"{head}\n\n{answer}\n\n[end of helper answer; full text: {result}]"
    deadline = time.time() + 2 * 3600
    while time.time() < deadline:
        status = tab_status(pane, socket)[0]
        if status in ("gone", "shell"):
            break                                   # the tab is gone, or the agent that asked has quit: never type into a shell
        if status == "idle":
            paste(pane, socket, f"mt-agent-{meta['id']}", text)
            meta["delivered"] = int(time.time())
            write_meta(meta)
            return
        time.sleep(2)
    meta["delivered"] = 0
    write_meta(meta)
    note = f"Helper {meta['id']} finished but its tab is gone or busy. Answer: {result}".replace('"', "'")
    subprocess.run(["osascript", "-e", f'display notification "{note}" with title "MultitaskTmux"'], capture_output=True)


def cmd_wait(argv):
    meta = read_meta(argv[0]) if argv else None
    if not meta:
        print("agent: unknown helper id", file=sys.stderr)
        return 2
    while True:
        meta = read_meta(meta["id"])
        if not meta:
            print("agent: the helper's files are gone", file=sys.stderr)
            return 1
        if meta["status"] != "running":
            break
        if not alive(meta):                         # the session died without a result
            time.sleep(1)
            meta = read_meta(meta["id"])
            if meta["status"] == "running":
                meta.update(status="failed", ended=int(time.time()))
                write_meta(meta)
            break
        time.sleep(1)
    return show(meta)


def show(meta):
    result = os.path.join(run_dir(meta["id"]), "result.md")
    if meta["status"] == "running":
        print(f"helper {meta['id']} is still running ({NAMES[meta['llm']]}, {(int(time.time()) - meta['started']) // 60} min)")
        return 0
    if os.path.exists(result):
        sys.stdout.write(open(result, errors="replace").read())
    else:
        print(f"[helper {meta['id']} {meta['status']} without an answer; log: {os.path.join(run_dir(meta['id']), 'log')}]")
    if meta["status"] != "done":
        print(f"\n[helper {meta['id']} status: {meta['status']}; log: {os.path.join(run_dir(meta['id']), 'log')}]")
        return 1
    return 0


def cmd_result(argv):
    meta = read_meta(argv[0]) if argv else None
    if not meta:
        print("agent: unknown helper id", file=sys.stderr)
        return 2
    return show(meta)


def recent(hours=24):
    out = []
    try:
        ids = os.listdir(agents_dir())
    except OSError:
        return out
    for aid in ids:
        meta = read_meta(aid)
        if meta and meta.get("started", 0) > time.time() - hours * 3600:
            if meta["status"] == "running" and not alive(meta) and time.time() - meta["started"] > 5:
                meta.update(status="failed", ended=int(time.time()))
                write_meta(meta)
            out.append(meta)
    return sorted(out, key=lambda m: m["started"])


def age(seconds):
    seconds = max(0, int(seconds))
    return f"{seconds}s" if seconds < 60 else f"{seconds // 60}m" if seconds < 3600 else f"{seconds // 3600}h"


def cmd_list(_):
    for m in recent():
        end = m.get("ended") or time.time()
        print(f"{m['id']}  {NAMES[m['llm']]:10}  {m['status']:7}  {age(end - m['started']):>4}  from {m.get('parent_label') or '-':3}  {m['name']}")
    return 0


def cmd_rows(argv):
    """Dashboard rows: running helpers, and the ones that ended in the last 10 minutes. argv: [session socket]."""
    now = time.time()
    G, N, GRN, RED = "\x1b[38;5;245m", "\x1b[0m", "\x1b[38;5;41m", "\x1b[38;5;203m"
    for m in recent(2):
        if argv and m.get("socket") and m["socket"] != argv[0]:
            continue
        src = f" {G}from {m['parent_label']}{N}" if m.get("parent_label") else ""
        if m["status"] == "running":
            line = f"{GRN}● working{N} {age(now - m['started'])}"
        elif now - m.get("ended", 0) < 600:
            line = f"{G}✔ done {age(now - m['ended'])}{N}" if m["status"] == "done" else f"{RED}✖ {m['status']} {age(now - m['ended'])}{N}"
        else:
            continue
        print(f"   ↳ {NAMES[m['llm']]} helper {line}{src} {G}{m['name'][:28]}{N}")
    return 0


def cmd_stop(argv):
    meta = read_meta(argv[0]) if argv else None
    if not meta:
        print("agent: unknown helper id", file=sys.stderr)
        return 2
    if meta["status"] == "running":
        meta.update(status="stopped", ended=int(time.time()))
        write_meta(meta)
        tmux("kill-session", "-t", "=" + meta["session"], socket=meta.get("socket") or None)
        print(f"helper {meta['id']} stopped")
    return 0


def main():
    cmds = {"run": cmd_run, "_work": cmd_work, "wait": cmd_wait, "result": cmd_result,
            "list": cmd_list, "rows": cmd_rows, "stop": cmd_stop}
    if len(sys.argv) < 2 or sys.argv[1] not in cmds:
        print(__doc__)
        sys.exit(2)
    sys.exit(cmds[sys.argv[1]](sys.argv[2:]) or 0)


if __name__ == "__main__":
    main()
