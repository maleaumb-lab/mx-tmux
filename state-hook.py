#!/usr/bin/python3 -I
"""Records each tmux pane's Claude state for the board dashboard.
States: working | input (Claude needs an answer/permission BEFORE doing the task)
        | review (Claude produced something to check) | ready (fresh session)."""
import json, os, sys

# Isolated Python omits the script directory from the import path.
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from mt_state import clear, put, state_path
try:
    import mt_last
except Exception:   # update in progress: the states still work, only the one-line summary is skipped
    mt_last = None
pane = os.environ.get("TMUX_PANE")
event = sys.argv[1]
try:
    data = json.load(sys.stdin)
except Exception:
    data = {}
if pane:
    base = state_path(pane)
else:            # no tab of its own: a session in Claude Code's background service, maybe shown in a tab (mt_bg.py)
    import mt_bg
    sid = data.get("session_id") if isinstance(data, dict) else None
    if not isinstance(sid, str) or not mt_bg.is_background(sid):
        sys.exit(0)
    if event == "SessionEnd":
        mt_bg.forget(sid)
        sys.exit(0)
    pane, base = mt_bg.pane_of(sid), mt_bg.saved(sid)
    os.makedirs(os.path.dirname(base), exist_ok=True)
    def put(_pane, state, note=""):
        mt_bg.put(sid, state, note)
PRODUCING = {"Edit", "Write", "NotebookEdit", "Artifact"}

def last_text():
    msg = data.get("last_assistant_message")
    if isinstance(msg, str) and msg:
        return msg
    path = data.get("transcript_path")
    try:
        lines = open(path).read().splitlines()[-200:]
    except Exception:
        return ""
    for line in reversed(lines):
        try:
            e = json.loads(line)
        except Exception:
            continue
        if e.get("type") != "assistant":
            continue
        c = e.get("message", {}).get("content", [])
        texts = [b.get("text", "") for b in c if isinstance(b, dict) and b.get("type") == "text"]
        if texts:
            return "\n".join(texts)
    return ""

def last(kind, text, probe=""):   # state/<pane>.last: what the tab wants, shown in the bar, the dashboard, the notification
    try:
        return mt_last.put(pane, kind, text, probe) if mt_last and pane else ""
    except Exception:
        return ""

tool = data.get("tool_name", "")
def tag(llm):   # a Claude typed by hand (not through the ▷ launcher) still shows as Claude; the launcher owns its own tabs
    if not os.environ.get("TMUX_PANE"):
        return
    import subprocess
    run = subprocess.run(["tmux", "show", "-p", "-v", "-t", pane, "@llm_run"], capture_output=True, text=True).stdout.strip()
    if not run:
        subprocess.run(["tmux", "set", "-p", "-t", pane, "@llm", llm], stderr=subprocess.DEVNULL)

if event == "SessionStart":
    tag("claude")
    if data.get("source") != "compact":   # a long conversation made shorter, often in the middle of an answer: what it was doing goes on
        put(pane, "ready")
elif event == "UserPromptSubmit":
    try: os.remove(base + ".produced")
    except FileNotFoundError: pass
    put(pane, "working")
elif event == "PreToolUse":
    if tool == "AskUserQuestion":
        last("question", mt_last.question_line(mt_last.tool_question(data.get("tool_input"))) if mt_last else "")
        put(pane, "input", "question")
    elif tool == "ExitPlanMode":
        last("answer", "plan ready for review")
        put(pane, "review", "plan")
    else:
        put(pane, "working")
elif event == "PermissionRequest":
    if mt_last:
        last(*mt_last.permission_text(tool, data.get("tool_input")))
    put(pane, "input", "permission")
elif event == "PostToolUse":
    if tool in PRODUCING or (tool.startswith("mcp__") and any(k in tool for k in ("create", "update", "publish", "send"))):
        with open(base + ".produced", "a") as f:   # the flag, and the files written this turn (view.py last)
            p = data.get("tool_input", {}).get("file_path") if isinstance(data.get("tool_input"), dict) else None
            if isinstance(p, str) and p and "\n" not in p:
                f.write(p + "\n")
    put(pane, "working")
elif event == "Notification":
    if data.get("notification_type") in ("permission_prompt", "elicitation_dialog"):
        if data.get("notification_type") == "elicitation_dialog":   # not a yes/no prompt: nothing to approve from outside
            last("ask", data.get("message") or "dialog")
        put(pane, "input", "permission")
elif event == "Stop":
    produced = os.path.exists(base + ".produced")
    text = last_text().strip()
    tail = text.splitlines()[-3:]
    asks = any("?" in l for l in tail)
    git = lid = ""
    if mt_last:
        try: git = "" if asks else mt_last.git_request(text)
        except Exception: git = ""
        if git: lid = last("git", git)
        elif asks: last("question", mt_last.question_line(text))
        else: last("answer", mt_last.last_line(text))
    if produced:
        put(pane, "review", "deliverable")
    elif asks:
        put(pane, "input", "question")
    else:
        put(pane, "review", "answer")
    if git and lid and not os.environ.get("MT_AGENT"):   # setting actions.auto_git: act.py checks it, and everything else
        import subprocess
        subprocess.Popen(["/usr/bin/python3", "-I", os.path.join(os.path.dirname(os.path.realpath(__file__)), "act.py"), "auto", pane, lid],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
elif event == "SessionEnd":
    tag("shell")
    clear(pane)
