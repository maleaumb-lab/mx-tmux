#!/usr/bin/python3 -I
"""Claude Code sessions that run in its background service ("← agents") and are only shown in a tab.

Their hooks have no $TMUX_PANE. The tab that shows one carries its name as the terminal title, and Claude Code's own
record (~/.claude/sessions/<pid>.json) gives the name of every running session: that is the link used here.
No record or no matching title: nothing happens, the tab keeps what it had.

state/bg/<session id> = "<state>|<time>|<note>"   what each background session last said, shown in a tab or not
@bg (pane option)     = the background session the tab shows
mt_bg.py sync         : tabs that now show another session take over its state (dashboard.sh, when a title or record changed);
                        a tab, background session or not, whose Claude stopped without a word (Esc, /compact) goes from working to ready"""
import json
import os
import re
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import mt_state

SHELLS = {"zsh", "bash", "sh", "fish"}


def tmux(*args):
    return subprocess.run(["tmux", *args], capture_output=True, text=True).stdout


def records():
    """The running sessions, as Claude Code records them."""
    folder = os.environ.get("MT_CLAUDE_SESSIONS") or os.path.join(
        os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude"), "sessions")
    out = []
    try:
        names = os.listdir(folder)
    except OSError:
        return out
    for name in names:
        if not name.endswith(".json"):
            continue
        try:
            with open(os.path.join(folder, name)) as fh:
                r = json.load(fh)
            os.kill(int(r["pid"]), 0)
        except (OSError, ValueError, KeyError, TypeError):
            continue
        if isinstance(r, dict) and r.get("sessionId"):
            out.append(r)
    return out


def is_background(sid):
    return bool(sid) and any(r["sessionId"] == sid and r.get("kind") == "bg" for r in records())


def tabs(recs):
    """[(pane, @bg, session it shows or "", its own session's record or None)] for every pane of the boards."""
    background = {}
    for r in recs:
        if r.get("kind") == "bg" and r.get("name"):
            background.setdefault(r["name"], []).append(r)
    own = {str(r.get("tmux", "")).rsplit(".", 1)[-1]: r for r in recs if r.get("tmux") and r.get("kind") != "bg"}
    out = []
    for line in tmux("list-panes", "-a", "-F", "#{pane_id}\x1f#{session_name}\x1f#{pane_current_command}\x1f#{@bg}\x1f#{pane_title}").splitlines():
        f = line.split("\x1f", 4)
        if len(f) < 5 or not f[1].startswith(("board", "mt-min")):
            continue
        pane, _, command, now, title = f
        mine = own.get(pane)
        title = re.sub(r"^\W\s+", "", title)          # "✳ name": the mark in front moves while it works
        found = background.get(title, [])
        if mine and mine.get("name") == title:        # its own session has that name too: only the one it was sent to the background as
            found = [r for r in found if mine.get("parkedJobId") and r.get("jobId") == mine["parkedJobId"]]
        sid = found[0]["sessionId"] if len(found) == 1 and command not in SHELLS else ""
        out.append((pane, now, sid, mine))
    return out


def saved(sid):
    return os.path.join(os.path.dirname(mt_state.state_path("x")), "bg", re.sub(r"[^\w-]", "", sid))


def put(sid, state, note=""):
    """What a hook of background session `sid` says. Returns the tab that shows it, or None."""
    path = saved(sid)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as fh:
        fh.write(f"{state}|{int(time.time())}|{note}")
    pane = pane_of(sid)
    if pane:
        tmux("set", "-p", "-t", pane, "@bg", sid)
        mt_state.put(pane, state, note)
    return pane


def pane_of(sid):
    return next((pane for pane, _, shown, _ in tabs(records()) if shown == sid), None)


def forget(sid):
    for path in (saved(sid), saved(sid) + ".produced"):
        try:
            os.remove(path)
        except OSError:
            pass


def stopped(recs, path):
    """The tab says "working", but Claude Code itself went idle after that: an answer stopped with Esc, or /compact. No hook tells."""
    try:
        with open(path) as fh:
            if fh.read().split("|", 1)[0] != "working":
                return False
        since = os.stat(path).st_mtime
        return bool(recs) and all(r.get("status") == "idle" and float(r["statusUpdatedAt"]) / 1000 > since for r in recs)
    except (OSError, KeyError, TypeError, ValueError):
        return False


def settle(recs):
    for r in recs:
        if r.get("kind") == "bg" and stopped([r], saved(r["sessionId"])):
            put(r["sessionId"], "ready")
    for pane, now, sid, mine in tabs(recs):
        if mine and not sid and not now:      # its own session; not one of another tmux server with the same pane number
            its = [r for r in recs if r.get("kind") != "bg" and re.fullmatch(r"(board|mt-min).*\." + pane, str(r.get("tmux", "")))]
            if stopped(its, mt_state.state_path(pane)):
                mt_state.put(pane, "ready")


def sync():
    recs = records()
    settle(recs)
    status = {r["sessionId"]: r.get("status") for r in recs if r.get("kind") == "bg"}
    for pane, now, sid, mine in tabs(recs):
        if sid == now:
            continue
        if sid:
            try:
                with open(saved(sid)) as fh:
                    text = fh.read()
            except OSError:       # it said nothing yet (started before this existed): Claude Code's own word
                text = ("working" if status.get(sid) == "busy" else "ready") + f"|{int(time.time())}|"
        else:                     # back to the tab's own session, or a shell
            if mine is None:
                tmux("set", "-p", "-u", "-t", pane, "@bg")
                continue
            text = ("working" if mine.get("status") == "busy" else "ready") + f"|{int(time.time())}|"
        state = text.split("|", 1)[0]
        mt_state.drop_last(pane)
        with open(mt_state.state_path(pane), "w") as fh:
            fh.write(text)
        # a result you opened is seen; a question still asks
        tmux("set", "-p", "-t", pane, "@state", state, ";", "set", "-p", "-t", pane, "@ack", "1" if state == "review" else "0", ";",
             *(["set", "-p", "-t", pane, "@bg", sid] if sid else ["set", "-p", "-u", "-t", pane, "@bg"]))


if __name__ == "__main__" and sys.argv[1:] == ["sync"]:
    sync()
