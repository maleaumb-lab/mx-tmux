#!/usr/bin/python3 -I
"""act.py : answer a waiting tab from the boards bar, the dashboard or a notification.
  act.py click <pane> <id> [source]   what the line of that tab offers: approve its permission prompt once, or type
                                      the one git command its answer asked for. <id> is the id the line was drawn with.
  act.py auto <pane> <id>             the git command typed without a click (setting actions.auto_git), once per answer
  act.py dash <dashboard pane> <row> <col>   a click in the dashboard: finds the "✓ allow" / "▶ run" under it
Nothing is typed unless everything still holds at this very moment: same id in state/<pane>.last, same @state,
not in copy mode, the prompt (or the empty input line) really on screen, and for git the command passes the
allowlist again and names a remote / branch that exists. Keys go through `tmux send-keys -l` (literal), never a shell.
Approval keys (checked on the real CLIs): Claude Code `1` = "1. Yes" (once); Codex `y` = "Yes, proceed" (this time).
Every attempt is logged to state/actions.log. Prints a short reason when nothing was done (exit 1)."""
import os
import re
import subprocess
import sys
import time
import unicodedata

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, HERE)
import mt_last   # noqa: E402

TMUX = "/opt/homebrew/bin/tmux" if os.access("/opt/homebrew/bin/tmux", os.X_OK) else "tmux"
ENV = dict(os.environ, PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin")
SGR = re.compile(r"\x1b\[([0-9;]*)m")
ANSI = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]")
AUTO_AGAIN = 600    # the same command is not typed by itself twice in the same tab within 10 minutes


def run(cmd, timeout=5, cwd=None):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=ENV, cwd=cwd, stdin=subprocess.DEVNULL)
        return r.returncode, r.stdout
    except Exception:
        return 1, ""


def tmux(*args):
    return run([TMUX, *args])


def settings(*keys):
    out = run([os.path.join(HERE, "settings.sh"), "get-many", *keys])[1].split("\n")
    return [(out[i].strip() if i < len(out) else "") for i in range(len(keys))]


def log(pane, label, action, result, text):
    try:
        with open(os.path.join(mt_last.state_dir(), "actions.log"), "a") as fh:
            fh.write("\t".join([time.strftime("%Y-%m-%dT%H:%M:%S"), pane, label, action, result, text]) + "\n")
    except OSError:
        pass


def pane_info(pane):
    """Live facts about the pane, None when it is gone (tmux answers for a dead target too: the id must match)."""
    sep = "\x1f"
    out = tmux("display", "-p", "-t", pane, sep.join(
        ["#{pane_id}", "#{@state}", "#{pane_in_mode}", "#{@llm}", "#{pane_current_command}", "#{@label}", "#{pane_dead}",
         "#{pane_current_path}"]))[1].rstrip("\n").split(sep)
    if len(out) < 8 or out[0] != pane or out[6] == "1":
        return None
    llm = out[3] if out[3] in ("claude", "codex") else ("codex" if out[4] == "codex" else "claude" if re.match(r"claude$|\d+\.\d+", out[4]) else "")
    return {"state": out[1], "mode": out[2], "llm": llm, "label": out[5] or pane, "cwd": out[7]}


def state_note(pane):
    try:
        with open(os.path.join(mt_last.state_dir(), pane.lstrip("%"))) as fh:
            f = fh.read().strip().split("|")
        return f[0], (f[2] if len(f) > 2 else "")
    except OSError:
        return "", ""


def screen(pane, colours=False):
    return tmux("capture-pane", "-p", "-t", pane, *(["-e"] if colours else []))[1].split("\n")


def prompt_on_screen(pane, llm, probe):
    """The permission prompt is on screen now, the cursor on its first option, and it is about the stored command."""
    lines = [l.strip() for l in screen(pane) if l.strip()][-30:]
    if llm == "claude":
        yes = any(re.fullmatch(r"❯\s*1\.\s+Yes", l) for l in lines) and any(re.match(r"[2-6]\.\s+No\b", l) for l in lines)
    else:
        yes = any(re.fullmatch(r"›\s*1\.\s+Yes, (proceed|just this once) \(y\)", l) for l in lines)
    if not yes:
        return False
    return not probe or probe in re.sub(r"\s+", "", "".join(lines))


def input_is_empty(pane, llm):
    """The CLI waits at an empty input line: nothing typed (a dim placeholder or suggestion does not count)."""
    mark = "❯" if llm == "claude" else "›"
    rows = [l for l in screen(pane, colours=True) if ANSI.sub("", l).lstrip().startswith(mark)]
    if not rows:
        return False
    rest = rows[-1].split(mark, 1)[1]
    if not ANSI.sub("", rest).strip():
        return True
    dim, i = False, 0
    while i < len(rest):   # is the first visible character after the prompt sign drawn dim?
        m = SGR.match(rest, i)
        if m:
            codes = [c or "0" for c in m.group(1).split(";")]
            k = 0
            while k < len(codes):
                if codes[k] in ("38", "48"):
                    k += 5 if codes[k + 1:k + 2] == ["2"] else 3
                    continue
                if codes[k] == "2":
                    dim = True
                elif codes[k] in ("0", "22"):
                    dim = False
                k += 1
            i = m.end()
        elif rest[i] == " ":
            i += 1
        else:
            break
    return dim


def git_live_ok(cmd, cwd):
    """Checked against the tab's folder (local refs only): it is a repository, the remote / branch named exists."""
    parsed = mt_last.git_parse(cmd)
    if not parsed or not cwd or not os.path.isdir(cwd):
        return False
    sub, flags, _, pos = parsed
    if run(["git", "-C", cwd, "rev-parse", "--is-inside-work-tree"], 4)[1].strip() != "true":
        return False
    if sub in ("push", "pull", "fetch") and pos:
        if pos[0] not in run(["git", "-C", cwd, "remote"], 4)[1].split():
            return False
    if sub == "checkout" and not flags:   # `git checkout <word>` on a file would throw its changes away: it must be a branch
        if run(["git", "-C", cwd, "show-ref", "--verify", "--quiet", "refs/heads/" + pos[0]], 4)[0] != 0:
            remote = run(["git", "-C", cwd, "for-each-ref", "--format=%(refname)", "refs/remotes/*/" + pos[0]], 4)[1].strip()
            if not remote or os.path.lexists(os.path.join(cwd, pos[0])):
                return False
    return True


def claim(pane, lid):
    """One action per line, whatever clicks twice or runs twice: the marker file can only be created once."""
    try:
        os.close(os.open(os.path.join(mt_last.state_dir(), f"{pane.lstrip('%')}.applied.{lid}"), os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600))
        return True
    except OSError:
        return False


def recently_auto(pane, cmd):
    try:
        with open(os.path.join(mt_last.state_dir(), "actions.log")) as fh:
            rows = fh.readlines()[-300:]
    except OSError:
        return False
    for row in rows:
        f = row.rstrip("\n").split("\t")
        if len(f) >= 6 and f[1] == pane and f[3] == "auto-git" and f[4] == "applied" and f[5] == cmd:
            try:
                if time.time() - time.mktime(time.strptime(f[0], "%Y-%m-%dT%H:%M:%S")) < AUTO_AGAIN:
                    return True
            except ValueError:
                pass
    return False


def act(pane, lid, source="bar", auto=False):
    """Returns (done, message)."""
    if not re.fullmatch(r"%\d+", pane or ""):
        return False, "No such tab"
    enabled, auto_on = settings("actions.enabled", "actions.auto_git")
    if enabled == "false" or (auto and auto_on != "true"):
        return False, "Actions are off in Settings"
    last = mt_last.read(pane)
    info = pane_info(pane)
    if not info:
        return False, "That tab is gone"
    label = info["label"]
    if not last or last[0] != lid:
        return False, f"{label} moved on: nothing done"
    _, kind, text, probe = last
    if kind not in ("permission", "git") or (auto and kind != "git"):
        return False, f"{label}: nothing to apply"
    action = ("auto-git" if auto else "git") if kind == "git" else "allow"

    def refuse(why):
        log(pane, label, action, "refused: " + why, text)
        return False, f"{label}: {why}, nothing done"

    if info["llm"] not in ("claude", "codex"):
        return refuse("no Claude or Codex in that tab")
    if info["mode"] != "0":
        return refuse("the tab is in copy mode")
    st, note = state_note(pane)
    if kind == "permission":
        if info["state"] != "input" or st != "input" or note != "permission":
            return refuse("no longer waiting on that permission")
        if not prompt_on_screen(pane, info["llm"], probe):
            return refuse("that permission prompt is no longer on screen")
        keys = ["1" if info["llm"] == "claude" else "y"]
    else:
        if info["state"] != "review" or st != "review":
            return refuse("no longer waiting at its answer")
        if not mt_last.git_ok(text) or not git_live_ok(text, info["cwd"]):
            return refuse("the command is not one the board may type")
        if auto and recently_auto(pane, text):
            return refuse("the same command already ran by itself a moment ago")
        ready = input_is_empty(pane, info["llm"])
        for _ in range(8 if auto else 0):      # right after the answer the input line may not be drawn yet
            if ready:
                break
            time.sleep(0.5)
            ready = input_is_empty(pane, info["llm"])
        if not ready:
            return refuse("its input line is not empty")
        keys = [("! " if info["llm"] == "claude" else "!") + text, "Enter"]
    # last look, then the claim: nothing may have changed while the checks ran
    again = mt_last.read(pane)
    now = pane_info(pane)
    if not again or again[0] != lid or not now or now["state"] != info["state"] or now["mode"] != "0":
        return refuse("it changed at the last moment")
    if not claim(pane, lid):
        return False, f"{label}: already applied"
    if tmux("send-keys", "-t", pane, "-l", keys[0])[0] != 0:
        return refuse("the keys could not be sent")
    if len(keys) > 1:
        time.sleep(0.2)
        tmux("send-keys", "-t", pane, keys[1])
    log(pane, label, action, "applied", text)
    if kind == "git":
        try:   # the line stays, without its button: the command was sent
            with open(mt_last.last_path(pane), "w") as fh:
                fh.write("\t".join([lid, "sent", "ran: " + text]) + "\n")
        except OSError:
            pass
        if auto:
            subprocess.Popen(["/usr/bin/python3", "-I", os.path.join(HERE, "notify.py"), pane, "ran", text], stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    return True, (f"{label}: allowed once" if kind == "permission" else f"{label}: ran {text.split()[0]} {text.split()[1]}")


def width(text):
    return sum(2 if unicodedata.east_asian_width(c) in "WF" and not "\U0001CE1A" <= c <= "\U0001CE21" else 0 if unicodedata.combining(c) else 1 for c in text)


def dash(pane, row, col):
    """A click at (row, col) of the dashboard: the button under it, the tab label left of it, the id it was drawn with."""
    line = tmux("capture-pane", "-p", "-t", pane, "-S", str(row), "-E", str(row))[1].split("\n")[0]
    m = re.search(r"📝 Note: (shown|hidden)", line)
    if m and width(line[:m.start()]) - 1 <= col <= width(line[:m.end()]) + 1:   # a tab's show / hide button for its note card
        labels = re.findall(r"\bT\d+\b", line[:m.start()])
        try:
            with open(os.path.join(mt_last.state_dir(), "dash.map")) as fh:
                rows = [r.rstrip("\n").split("|") for r in fh]
        except OSError:
            return False, ""
        for r in rows:
            if labels and len(r) == 3 and r[0] == labels[-1] and r[2] == "NOTE":
                subprocess.run([os.path.join(HERE, "note.sh"), "toggle", r[1]], capture_output=True)
                return True, ""
        return False, ""
    for m in re.finditer(r"✓ allow|▶ run", line):
        if width(line[:m.start()]) - 1 <= col <= width(line[:m.end()]):
            labels = re.findall(r"\bT\d+\b", line[:m.start()])
            if not labels:
                return False, ""
            try:
                with open(os.path.join(mt_last.state_dir(), "dash.map")) as fh:
                    rows = [r.rstrip("\n").split("|") for r in fh]
            except OSError:
                return False, ""
            for r in rows:
                if len(r) == 3 and r[0] == labels[-1]:
                    return act(r[1], r[2], "dashboard")
    return False, ""


def main():
    a = sys.argv[1:]
    if len(a) >= 3 and a[0] == "click":
        done, msg = act(a[1], a[2], a[3] if len(a) > 3 else "bar")
    elif len(a) == 3 and a[0] == "auto":
        time.sleep(float(os.environ.get("MT_AUTO_DELAY", "1.5")))   # let the CLI draw its input line first
        done, msg = act(a[1], a[2], "auto", auto=True)
    elif len(a) == 4 and a[0] == "dash" and a[2].isdigit() and a[3].isdigit():
        done, msg = dash(a[1], int(a[2]), int(a[3]))
    else:
        print("usage: act.py click <pane> <id> [source] | auto <pane> <id> | dash <pane> <row> <col>", file=sys.stderr)
        return 2
    if msg:
        print(msg)
    return 0 if done else 1


if __name__ == "__main__":
    sys.exit(main())
