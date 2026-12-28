#!/usr/bin/python3 -I
"""notify.py <pane> <state> [note] : macOS notification when a tab needs you (started in the background by mt_state.put).
Sent only when you are not looking at the tab: Terminal not frontmost, board not attached, or tab not the active pane.
Env (tests): MT_NOTIFY_LOG=<file> appends what would be sent instead of sending; MT_NOTIFY_FRONT=<app name> replaces the
frontmost-app check; MT_NOTIFY_WINDOW=<seconds> replaces the 20 s per-tab coalescing window; MT_NOTIFIER / MT_OSASCRIPT
replace the two programs that deliver.
The body carries what the tab wants in one line (state/<pane>.last). When that line can be applied (a permission to
approve once, one git command to run) the banner gets a button; it does what a click in the boards bar does (act.py).
`notify.py <pane> ran <command>` tells that a git command was typed by itself (setting actions.auto_git).
`notify.py <pane> view <file name>` tells that a file waits in the viewer (view.py); its click also shows the window.
`notify.py send --title T --message M [--subtitle S] [--icon PNG] [--group G] [--open URL] [--sound]` is the same
delivery for another program (the CRM): a banner with that program's logo as its picture.
Delivery, first that works: the notifier app (app/notifier/build.sh: "MultitaskTmux Notifier.app", or "CRM Notifier.app"
for `send --app crm`), whose own icon is the logo on the left of the banner and which runs the click / button commands
as argument lists (state/notify/<group>.json, never a shell line); then terminal-notifier (logo as the picture on the
right); then a plain osascript banner (no click, no button). Tests: MT_NOTIFIER_NATIVE replaces the notifier program."""
import json
import os
import re
import shlex
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, HERE)   # isolated Python leaves the script folder out
try:
    import mt_last
except Exception:
    mt_last = None
TMUX = "/opt/homebrew/bin/tmux" if os.access("/opt/homebrew/bin/tmux", os.X_OK) else "tmux"
ENV = dict(os.environ, PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin")


def run(cmd, timeout=5):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=ENV).stdout
    except Exception:
        return ""


def tmux(*args):
    return run([TMUX, *args])


def setting(keys):
    out = run([os.path.join(HERE, "settings.sh"), "get-many", *keys]).split("\n")
    return [(out[i].strip() if i < len(out) else "") for i in range(len(keys))]


def front_app():
    if "MT_NOTIFY_FRONT" in os.environ:
        return os.environ["MT_NOTIFY_FRONT"]
    asn = run(["/usr/bin/lsappinfo", "front"]).strip()
    if not asn:
        return ""
    m = re.search(r'"LSDisplayName"="([^"]*)"', run(["/usr/bin/lsappinfo", "info", "-only", "name", asn]))
    return m.group(1) if m else ""


def kind_of(state, note):
    if state == "input":
        return "input", "needs your input (" + ("question" if note == "question" else "permission") + ")"
    if state == "review" and note == "answer":
        return "done", "done"
    if state == "review":
        return "review", "ready for review"
    if state == "ran":
        return "enabled", "ran: " + (mt_last.sanitize(note, 120) if mt_last else note)
    if state == "view":
        return "review", (mt_last.sanitize(note, 80) if mt_last else note[:80]) + " is ready to view"
    return None, None


def click_command(board, pane):
    ws = os.path.join(HERE, "ws.sh")
    t = shlex.quote(TMUX)
    if os.access(ws, os.X_OK):
        switch = f"{shlex.quote(ws)} switch {shlex.quote(board)}"
    else:
        switch = f'{t} switch-client -c "$({t} list-clients -F "#{{client_name}}" | head -n 1)" -t {shlex.quote(board)}'
    tt = os.environ.get("TMUX_TMPDIR")
    pre = f"TMUX_TMPDIR={shlex.quote(tt)} " if tt else ""
    p = shlex.quote(pane)
    return f"{pre}{switch}; {t} select-window -t {p}; {t} select-pane -t {p}; /usr/bin/open -a Terminal"


APPS = {"board": "MultitaskTmux Notifier", "crm": "CRM Notifier"}


def native(app):
    """The notifier program of that app (board | crm), if built. Never the real one while a test replaces the others."""
    forced = os.environ.get("MT_NOTIFIER_NATIVE")
    if forced:
        return forced
    if os.environ.get("MT_NOTIFIER") or os.environ.get("MT_OSASCRIPT"):
        return None
    p = os.path.join(os.path.expanduser("~/Applications"), APPS.get(app, APPS["board"]) + ".app", "Contents", "MacOS", "MultitaskTmuxNotifier")
    return p if os.access(p, os.X_OK) else None


def backend(app):
    if native(app):
        return "native:" + (app if app in APPS else "board")
    tn = os.environ.get("MT_NOTIFIER") or next(
        (p for p in ("/opt/homebrew/bin/terminal-notifier", "/usr/local/bin/terminal-notifier") if os.access(p, os.X_OK)), None)
    return "terminal-notifier" if tn else "osascript"


def click_steps(board, pane):
    """The click as programs with arguments (for the notifier app): show that board, select the tab, bring Terminal."""
    ws = os.path.join(HERE, "ws.sh")
    first = [ws, "switch", board] if os.access(ws, os.X_OK) else [TMUX, "switch-client", "-t", board]
    return [first, [TMUX, "select-window", "-t", pane], [TMUX, "select-pane", "-t", pane], ["/usr/bin/open", "-a", "Terminal"]]


def step_env():
    return {k: os.environ[k] for k in ("TMUX_TMPDIR", "MT_STATE") if os.environ.get(k)}


def board_icon():
    """The logo chosen for the app (setting app.icon), as a picture file."""
    choice = setting(["app.icon"])[0]
    for name in (f"option_{choice}.png" if choice.isdigit() else "current.png", "current.png"):
        p = os.path.join(HERE, "app", "icon-options", name)
        if os.path.isfile(p):
            return p
    return ""


def send(argv):
    """notify.py send ... : a banner for another program, same delivery, its own logo."""
    opt = {"title": "", "subtitle": "", "message": "", "icon": "", "group": "", "open": "", "app": "crm", "sound": False}
    while argv:
        a = argv.pop(0)
        if a == "--sound":
            opt["sound"] = True
        elif a[:2] == "--" and a[2:] in opt and argv:
            opt[a[2:]] = argv.pop(0)
    if not opt["message"]:
        return
    icon = opt["icon"] if os.path.isfile(opt["icon"]) else ""
    url = opt["open"] if re.match(r"https?://", opt["open"]) else ""
    click = "/usr/bin/open " + shlex.quote(url) if url else ""
    app = opt["app"] if opt["app"] in APPS else "crm"
    log = os.environ.get("MT_NOTIFY_LOG")
    if log:
        with open(log, "a") as fh:
            fh.write("\t".join([opt["title"], opt["subtitle"], opt["message"], click, icon, backend(app)]) + "\n")
        return
    body, line = (opt["subtitle"], opt["message"]) if opt["subtitle"] else (opt["message"], "")
    deliver(opt["title"] or "Notification", body, line, opt["sound"], click, "", "", "", icon=icon, group=opt["group"] or f"mt-send-{app}",
            app=app, steps=[["/usr/bin/open", url]] if url else [])


def main():
    if len(sys.argv) > 1 and sys.argv[1] == "send":
        return send(sys.argv[2:])
    if len(sys.argv) < 3 or os.environ.get("MT_AGENT"):
        return
    pane, state = sys.argv[1], sys.argv[2]
    note = sys.argv[3] if len(sys.argv) > 3 else ""
    kind, text = kind_of(state, note)
    if not kind:
        return
    en, on_kind, sound, actions, auto_git = setting(
        ["notifications.enabled", "notifications." + kind, "notifications.sound", "actions.enabled", "actions.auto_git"])
    if en == "false" or on_kind == "false":
        return
    sep = "\x1f"
    info = tmux("display", "-p", "-t", pane, sep.join(
        ["#{session_name}", "#{@task_name}", "#{session_attached}", "#{pane_active}", "#{window_active}", "#{@label}", "#{@name}",
         "#{@shared}#{@slot}", "#{@min_board}"])).rstrip("\n")
    f = info.split(sep)
    if len(f) < 8:
        return   # the pane is gone
    session, task, attached, pane_active, win_active, label, name, fixture = f[:8]
    minimized = f[8] if len(f) > 8 else ""
    if minimized:   # a minimized tab (tabs.sh minimize) waits in a hidden session: name its board, the click restores it first
        session, attached = minimized, "0"
        task = tmux("display", "-p", "-t", "=" + minimized + ":", "#{@task_name}").strip()
    if fixture or label in ("SIDEBAR", "DASHBOARD"):
        return   # the boards bar, the dashboard, the CRM box and their placeholders are not tabs
    looking = (front_app() == "Terminal" and (attached.isdigit() and int(attached) > 0)
               and pane_active == "1" and win_active == "1")
    if looking and not (state == "view" and os.environ.get("MT_NOTIFY_FORCE")):   # a file to view: the banner is the only sign
        return
    ran = state in ("ran", "view")   # their own events, not coalesced with the tab's state (view.py spaces its own)
    # coalescing: one notification per tab per window, a per-tab timestamp file next to the state files
    window = float(os.environ.get("MT_NOTIFY_WINDOW", "20"))
    base = os.path.join(os.environ.get("MT_STATE") or os.path.expanduser("~/.config/tmux-board/state"), pane.lstrip("%") + ".notified")
    try:
        if not ran and time.time() - os.path.getmtime(base) < window:
            return
    except OSError:
        pass
    try:
        with open(base, "w"):   # the state folder is there whenever a board runs; never recreated (a test server that is gone)
            pass
    except OSError:
        pass
    board = task or ("board-1" if session == "board" else session)     # as in the boards bar
    title = "MultitaskTmux · " + board
    body = (label or pane) + (" · " + name if name else "") + ": " + text
    # what the tab wants, and the button when it can be applied from here
    line = action = lid = ""
    last = mt_last.read(pane) if mt_last and not ran else None
    if last:
        lid, lkind, ltext = last[0], last[1], last[2]
        line = ("permission: " if lkind in ("permission", "ask") else "▶ " if lkind == "git" else "") + ltext
        if actions != "false" and not (lkind == "git" and auto_git == "true"):   # typed by itself: a second banner says "ran: ..."
            action = {"permission": "Allow once", "git": "Run"}.get(lkind, "")
    click, steps = click_command(session, pane), click_steps(session, pane)
    if minimized:
        tabs = os.path.join(HERE, "tabs.sh")
        click = f"BOARD={shlex.quote(minimized)} {shlex.quote(tabs)} restore {shlex.quote(pane)}; " + click
        steps.insert(0, [tabs, "restore", pane])
    group = "mt-" + pane.lstrip("%")
    if state == "view":              # the click also shows the viewer window (the tab may already be the selected one)
        st = os.environ.get("MT_STATE")
        click += "; " + (f"MT_STATE={shlex.quote(st)} " if st else "") + shlex.quote(os.path.join(HERE, "view.py")) + " sync"
        group += "-view"
        steps.append([os.path.join(HERE, "view.py"), "sync"])
    icon = board_icon()
    log = os.environ.get("MT_NOTIFY_LOG")
    if log:
        with open(log, "a") as fh:
            fh.write("\t".join([title, body, "sound" if sound == "true" else "silent", click, line, action, icon, backend("board")]) + "\n")
        return
    deliver(title, body, line, sound == "true", click, action, pane, lid, icon=icon, group=group, steps=steps,
            act=[["/usr/bin/python3", "-I", os.path.join(HERE, "act.py"), "click", pane, lid, "notification"]] if action else [])


def deliver(title, body, line, sound, click, action, pane, lid, icon="", group="", app="board", steps=None, act=None):
    """The notifier app when it is built and allowed (its icon = the logo; click = go to the tab, button = act);
    else terminal-notifier when it is there and works; else a plain osascript banner."""
    sub, msg = (body, line) if line else ("", body)
    group = group or "mt-" + pane.lstrip("%")
    nb = native(app)
    if nb:
        folder = os.path.join(os.environ.get("MT_STATE") or os.path.expanduser("~/.config/tmux-board/state"), "notify")
        spec = os.path.join(folder, re.sub(r"[^A-Za-z0-9_.-]", "_", group) + ".json")   # one per group, like its banner
        try:
            os.makedirs(folder, exist_ok=True)
            with open(spec + ".tmp", "w") as fh:
                json.dump({"title": title, "subtitle": sub, "message": msg, "group": group, "sound": bool(sound), "action": action or "",
                           "click": steps or [], "act": act or [], "env": step_env()}, fh)
            os.replace(spec + ".tmp", spec)
            r = subprocess.run([nb, "post", spec], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=45, env=ENV)
            if r.returncode == 0:
                return
        except (OSError, subprocess.SubprocessError):
            pass
        # not allowed in System Settings > Notifications (exit 3), or no answer to the first-use question: the next one
    if msg[:1] in "-[":
        msg = "· " + msg   # terminal-notifier would read a leading - or [ as an option
    tn = os.environ.get("MT_NOTIFIER") or next(
        (p for p in ("/opt/homebrew/bin/terminal-notifier", "/usr/local/bin/terminal-notifier") if os.access(p, os.X_OK)), None)
    if tn:
        cmd = [tn, "-title", title, "-message", msg, "-group", group]
        if click:
            cmd += ["-execute", click]
        if icon:
            cmd += ["-contentImage", icon]
        if sub:
            cmd += ["-subtitle", sub]
        if sound:
            cmd += ["-sound", "default"]
        if action:   # terminal-notifier 3.x: waits for the answer and prints the button's title
            cmd += ["-action", action, "-timeout", "600"]
        try:
            r = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=630 if action else 10, env=ENV)
        except subprocess.TimeoutExpired:
            return
        except OSError:
            r = None
        if r is not None and (r.returncode == 0 or (action and r.returncode == 6)):   # 6 = nobody answered in time
            if action and r.stdout.strip() == action:
                subprocess.run(["/usr/bin/python3", "-I", os.path.join(HERE, "act.py"), "click", pane, lid, "notification"],
                               stdin=subprocess.DEVNULL, capture_output=True, timeout=30, env=ENV)
            return
        # refused (e.g. rc 3 "Notifications are not allowed for this application"): fall back, without click or button
    script = ["-e", "on run argv", "-e", "display notification (item 2 of argv) with title (item 1 of argv)" +
              (" subtitle (item 3 of argv)" if sub else "") + (' sound name "default"' if sound else ""), "-e", "end run", title, msg, sub]
    subprocess.run([os.environ.get("MT_OSASCRIPT") or "/usr/bin/osascript", *script], stdin=subprocess.DEVNULL, capture_output=True, timeout=10, env=ENV)

try:
    main()
except Exception:
    pass
