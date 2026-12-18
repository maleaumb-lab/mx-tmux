"""Write the board state and apply its tmux alerts."""
import os
import subprocess
import time


def state_path(pane):
    directory = os.environ.get("MT_STATE") or os.path.expanduser("~/.config/tmux-board/state")
    return os.path.join(directory, pane.lstrip("%"))


def put(pane, state, note=""):
    base = state_path(pane)
    prev = subprocess.run(["tmux", "show", "-p", "-v", "-t", pane, "@state"], capture_output=True, text=True).stdout.strip()
    os.makedirs(os.path.dirname(base), exist_ok=True)
    with open(base, "w") as f:
        f.write(f"{state}|{int(time.time())}|{note}")
    subprocess.run(["tmux", "set", "-p", "-t", pane, "@state", state],
                   stderr=subprocess.DEVNULL)
    if state not in ("input", "review"):   # the line that said what the tab wanted (mt_last.py) goes with the wait
        drop_last(pane)
    if prev != state:   # same alert repeated (e.g. Notification after PermissionRequest) keeps its acknowledgement
        subprocess.run(["tmux", "set", "-p", "-t", pane, "@ack", "0"], stderr=subprocess.DEVNULL)
    here = os.path.dirname(os.path.realpath(__file__))
    notify = os.path.join(here, "notify.py")
    if prev != state and state in ("input", "review") and not os.environ.get("MT_AGENT") and os.path.exists(notify):
        subprocess.Popen(["/usr/bin/python3", "-I", notify, pane, state, note], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)   # never waited for
    alerts = os.path.join(here, "alerts.sh")
    if os.access(alerts, os.X_OK):
        subprocess.Popen([alerts, "apply", pane], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)


def drop_last(pane):
    try:
        import mt_last
        mt_last.clear(pane)
    except Exception:
        pass


def clear(pane):
    base = state_path(pane)
    drop_last(pane)
    for p in (base, base + ".produced"):
        try: os.remove(p)
        except FileNotFoundError: pass
    subprocess.run(["tmux", "set", "-p", "-u", "-t", pane, "@state"], stderr=subprocess.DEVNULL)
    alerts = os.path.join(os.path.dirname(os.path.realpath(__file__)), "alerts.sh")
    if os.access(alerts, os.X_OK):
        subprocess.run([alerts, "apply", pane], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
