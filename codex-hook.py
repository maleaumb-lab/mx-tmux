#!/usr/bin/python3 -I
"""Translate native Codex CLI events into board state."""
import json
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from codex_usage import save as save_usage
from mt_state import clear, put, state_path
try:
    import mt_last
except Exception:   # update in progress: states still work, the one-line summary is skipped
    mt_last = None


def last(pane, kind, text, probe=""):   # state/<pane>.last: what the tab wants (bar, dashboard, notification)
    try:
        return mt_last.put(pane, kind, text, probe) if mt_last else ""
    except Exception:
        return ""


def main():
    pane = os.environ.get("TMUX_PANE")
    launch = os.environ.get("MT_LLM_RUN")
    if not pane or not launch:
        return
    current = subprocess.run(
        ["tmux", "show", "-p", "-v", "-t", pane, "@llm_run"],
        capture_output=True, text=True,
    )
    if current.returncode or current.stdout.strip() != launch:
        return
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return
    if not isinstance(data, dict):
        return
    event = data.get("hook_event_name")
    session = data.get("session_id")
    if session and event == "SessionStart" and data.get("source") != "compact":
        subprocess.run(["tmux", "set", "-p", "-t", pane, "@codex_session", session])
    elif session:
        active = subprocess.run(
            ["tmux", "show", "-p", "-v", "-t", pane, "@codex_session"],
            capture_output=True, text=True,
        ).stdout.strip()
        if active and active != session:
            return

    tool = data.get("tool_name") or ""
    base = state_path(pane)
    produced = base + ".produced"
    if event == "SessionStart" and data.get("source") != "compact":
        try:
            os.unlink(base + ".status.json")
        except FileNotFoundError:
            pass
        put(pane, "ready")
    elif event == "UserPromptSubmit":
        if os.path.exists(produced):
            os.unlink(produced)
        put(pane, "working")
    elif event == "PermissionRequest":
        if mt_last:
            last(pane, *mt_last.permission_text(tool or "permission", data.get("tool_input")))
        put(pane, "input", "permission")
    elif event == "PreToolUse":
        if tool.split("__")[-1] in {"request_user_input", "request_user_input_async"}:
            if mt_last:
                last(pane, "question", mt_last.question_line(mt_last.tool_question(data.get("tool_input"))))
            put(pane, "input", "question")
        else:
            put(pane, "working")
    elif event == "PostToolUse":
        put(pane, "working")
        if tool == "apply_patch" or (
            tool.startswith("mcp__") and any(word in tool for word in ("create", "update", "publish", "send"))
        ):
            with open(produced, "a") as f:   # the flag, and the files written this turn (view.py last)
                args = data.get("tool_input")
                patch = "\n".join(v for v in (args.values() if isinstance(args, dict) else [args]) if isinstance(v, str))
                for p in re.findall(r"^\*\*\* (?:Add|Update) File: (.+)$", patch, re.M):
                    f.write(os.path.join(str(data.get("cwd") or ""), p.strip()) + "\n")
    elif event == "Stop":
        text = (data.get("last_assistant_message") or "").strip()
        if not isinstance(text, str):
            text = ""
        tail = text.splitlines()[-3:]
        asks = any("?" in line for line in tail)
        git = lid = ""
        if mt_last:
            try:
                git = "" if asks else mt_last.git_request(text)
            except Exception:
                git = ""
            if git:
                lid = last(pane, "git", git)
            elif asks:
                last(pane, "question", mt_last.question_line(text))
            else:
                last(pane, "answer", mt_last.last_line(text))
        if os.path.exists(produced):
            put(pane, "review", "deliverable")
        elif asks:
            put(pane, "input", "question")
        else:
            put(pane, "review", "answer")
        if git and lid and not os.environ.get("MT_AGENT"):   # setting actions.auto_git: act.py checks it, and everything else
            subprocess.Popen(["/usr/bin/python3", "-I", os.path.join(os.path.dirname(os.path.realpath(__file__)), "act.py"), "auto", pane, lid],
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        save_usage(data.get("transcript_path"), base + ".status.json")
        print("{}")
    elif event == "Interrupt":
        put(pane, "ready")
    elif event == "SessionEnd":
        clear(pane)


if __name__ == "__main__":
    main()
