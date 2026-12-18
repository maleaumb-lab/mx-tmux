#!/usr/bin/python3 -I
"""gitbar.py <state dir> <sidebar pane|-> <force 0|1> --board <name> <main dir> [dir ...] [--board ...]
Background refresher for the git line of the boards bar (started by sidebar.sh, never waited for).
Writes state/git.<board>:  line 1  ts|branch|changed files|ahead|behind|other repos|pull request|slow
                           line 2  the folder of the board's most recently used tab (the bar asks again when it moves)
An empty branch = no repository. Local refs only: never a fetch. Every git call has a timeout; a repository that is
too slow is retried without untracked files, then shown as "●?" and asked only every 2 minutes.
One status per repository per 30 s whatever the number of boards on it (state/gitrepo.<key>); the pull request
(gh, only when installed, logged in and the remote is GitHub; setting git.pr) is cached 5 minutes (state/gitpr.<key>)."""
import hashlib
import json
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.realpath(__file__))
ENV = dict(os.environ, PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin", GIT_OPTIONAL_LOCKS="0", GIT_TERMINAL_PROMPT="0")
TTL, TTL_SLOW, TTL_PR = 30, 120, 300
T_STATUS = float(os.environ.get("MT_GIT_TIMEOUT", "4"))


def run(cmd, timeout, cwd=None):
    """(rc, stdout); rc None when it timed out."""
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=ENV, cwd=cwd, stdin=subprocess.DEVNULL)
        return r.returncode, r.stdout
    except subprocess.TimeoutExpired:
        return None, ""
    except Exception:
        return 1, ""


def key(text):
    return hashlib.sha1(text.encode("utf-8", "replace")).hexdigest()[:16]


def clean(text):
    return "".join(c for c in text if c.isprintable() and c != "|").strip()


def read(path):
    try:
        with open(path) as fh:
            return fh.read().split("\n")
    except OSError:
        return []


def write(path, text):
    try:
        with open(path + ".tmp", "w") as fh:
            fh.write(text)
        os.replace(path + ".tmp", path)
    except OSError:
        pass


def root_of(folder):
    if not folder or not os.path.isdir(folder):
        return ""
    rc, out = run(["git", "-C", folder, "rev-parse", "--show-toplevel"], 3)
    return out.strip() if rc == 0 else ""


def parse(out):
    branch, oid, ahead, behind, dirty = "", "", 0, 0, 0
    for line in out.split("\n"):
        if line.startswith("# branch.head "):
            branch = line[14:]
        elif line.startswith("# branch.oid "):
            oid = line[13:]
        elif line.startswith("# branch.ab "):
            for part in line[12:].split():
                if part[:1] == "+" and part[1:].isdigit():
                    ahead = int(part[1:])
                elif part[:1] == "-" and part[1:].isdigit():
                    behind = int(part[1:])
        elif line and not line.startswith("#"):
            dirty += 1
    if branch == "(detached)":
        branch = "@" + oid[:7]
    return clean(branch), dirty, ahead, behind


def status(state, root, force):
    """branch, dirty ("?" unknown), ahead, behind, slow : from the 30 s cache of that repository, else from git."""
    cache = os.path.join(state, "gitrepo." + key(root))
    old = (read(cache) or [""])[0].split("|")
    if len(old) == 6 and old[0].isdigit():
        age = time.time() - int(old[0])
        if age < 3 or (not force and age < (TTL_SLOW if old[5] == "1" else TTL)):
            return old[1], old[2], old[3], old[4], old[5]
    base = ["git", "-C", root, "--no-optional-locks", "status", "--porcelain=v2", "--branch"]
    slow = "0"
    rc, out = run(base, T_STATUS)
    if rc is None:   # huge tree or slow disk: once more without looking for untracked files
        slow = "1"
        rc, out = run(base + ["--untracked-files=no"], T_STATUS)
    if rc == 0:
        branch, dirty, ahead, behind = parse(out)
        res = (branch, str(dirty), str(ahead), str(behind), slow)
    else:
        rc2, out2 = run(["git", "-C", root, "rev-parse", "--abbrev-ref", "HEAD"], 2)
        res = (clean(out2) if rc2 == 0 else "?", "?", "0", "0", "1" if rc is None else slow)
    write(cache, "|".join([str(int(time.time())), *res]) + "\n")
    return res


def pr_of(state, root, branch):
    """"#12✓" (checks pass) / "#12✗" (a check fails) / "#12●" (running) / "#12" for the open pull request of the branch, else ""."""
    if not branch or branch.startswith("@") or branch == "?":
        return ""
    cache = os.path.join(state, "gitpr." + key(root + "\n" + branch))
    old = (read(cache) or [""])[0].split("|")
    if len(old) == 2 and old[0].isdigit() and time.time() - int(old[0]) < TTL_PR:
        return old[1]
    gh = os.environ.get("MT_GH") or next((p for p in ("/opt/homebrew/bin/gh", "/usr/local/bin/gh") if os.access(p, os.X_OK)), "")
    text = ""
    if gh and "github.com" in run(["git", "-C", root, "config", "--get-regexp", r"^remote\..*\.url$"], 2)[1] \
            and run([gh, "auth", "token"], 3)[0] == 0:
        rc, out = run([gh, "pr", "view", branch, "--json", "number,state,statusCheckRollup"], 10, cwd=root)
        try:
            pr = json.loads(out) if rc == 0 else {}
        except ValueError:
            pr = {}
        if isinstance(pr, dict) and pr.get("state") == "OPEN" and isinstance(pr.get("number"), int):
            checks = [c for c in (pr.get("statusCheckRollup") or []) if isinstance(c, dict)]
            ends = [(c.get("conclusion") or c.get("state") or "").upper() for c in checks]
            mark = ""
            if any(e in ("FAILURE", "ERROR", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED") for e in ends):
                mark = "✗"
            elif any(e in ("", "PENDING", "EXPECTED", "QUEUED", "IN_PROGRESS") for e in ends):
                mark = "●"
            elif ends:
                mark = "✓"
            text = f"#{pr['number']}{mark}"
    write(cache, f"{int(time.time())}|{text}\n")
    return text


def main():
    a = sys.argv[1:]
    if len(a) < 5:
        return 2
    state, pane, force = a[0], a[1], a[2] == "1"
    if not os.path.isdir(state):
        return 0   # the board (or a test server) is gone: never recreate its folder
    boards, cur = [], None
    for word in a[3:]:
        if word == "--board":
            cur = None
        elif cur is None:
            cur = [word, []]
            boards.append(cur)
        else:
            cur[1].append(word)
    want_pr = None
    roots, changed, later = {}, False, []
    for name, dirs in boards:
        if not name.startswith("board") or "/" in name or not dirs:
            continue
        for d in dirs:
            if d not in roots:
                roots[d] = root_of(d)
        mine = []
        for d in dirs:
            if roots[d] and roots[d] not in mine:
                mine.append(roots[d])
        target = os.path.join(state, "git." + name)
        before = (read(target) or [""])[0].split("|")
        if mine:
            branch, dirty, ahead, behind, slow = status(state, mine[0], force)
            pr = before[6] if len(before) == 8 and before[1] == branch else ""
            fields = [branch, dirty, ahead, behind, str(len(mine) - 1), pr, slow]
            later.append((target, dirs[0], mine[0], fields))
        else:
            fields = ["", "0", "0", "0", "0", "", "0"]
        changed |= before[1:] != fields
        write(target, "|".join([str(int(time.time())), *fields]) + "\n" + dirs[0] + "\n")
    wake(pane, changed)
    # pull requests last: gh talks to the network, the line above is already on screen
    changed = False
    for target, main_dir, root, fields in later:
        if want_pr is None:
            want_pr = run([os.path.join(HERE, "settings.sh"), "get", "git.pr"], 5)[1].strip() != "false"
        if not want_pr:
            new = ""
        else:
            new = pr_of(state, root, fields[0])
        if new != fields[5]:
            fields[5] = new
            changed = True
            write(target, "|".join([str(int(time.time())), *fields]) + "\n" + main_dir + "\n")
    wake(pane, changed)
    return 0


def wake(pane, changed):
    if changed and pane.startswith("%"):
        run(["/opt/homebrew/bin/tmux" if os.access("/opt/homebrew/bin/tmux", os.X_OK) else "tmux", "send-keys", "-t", pane, "g"], 3)


if __name__ == "__main__":
    sys.exit(main())
