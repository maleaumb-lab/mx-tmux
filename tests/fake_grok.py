#!/usr/bin/python3 -I
"""A stand-in for xAI's `grok` (Grok Build 2: the events, exit codes and messages of the real one). Its folder ($FAKE_GROK) holds:
requests (one JSON line per question), calls (every command line), signed_in (exists = signed in)."""
import json
import os
import signal
import sys
import time

DIR = os.environ["FAKE_GROK"]
argv = sys.argv[1:]
with open(os.path.join(DIR, "calls"), "a") as f:
    f.write(" ".join(argv) + "\n")
mark = os.path.join(DIR, "signed_in")


def ev(kind, /, **data):
    print(json.dumps({"type": kind, **data}), flush=True)


def fail(text):
    ev("error", message=text)
    print("Error: " + text, file=sys.stderr)
    sys.exit(1)


def stopped(n, _):
    with open(os.path.join(DIR, "stopped"), "a") as f:
        f.write(f"{n}\n")
    ev("end", stopReason="cancelled", sessionId=sid, requestId="", usage_is_incomplete=True)
    os._exit(128 + n)


if argv[:1] == ["whoami"]:      # exit 0 either way, as the real one
    print(json.dumps({"isAuthenticated": os.path.exists(mark)}) if not os.path.exists(os.path.join(DIR, "old")) else "error: unknown command")
elif argv == ["login"]:
    open(mark, "w").close()
elif argv == ["logout"]:
    if os.path.exists(mark):
        os.remove(mark)
elif argv == ["models"]:
    print("Default model: grok-4.6\n\nAvailable models:\n  * grok-4.6 (default)")
elif argv == ["usage"]:
    print("Weekly usage: 12%")
elif "-p" in argv:
    sid = argv[argv.index("--resume") + 1] if "--resume" in argv else ""
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, stopped)
    q = sys.stdin.read().rstrip("\n")
    with open(os.path.join(DIR, "requests"), "a") as f:
        f.write(json.dumps({"q": q, "argv": argv, "cwd": os.getcwd(), "env": dict(os.environ)}) + "\n")
    sid = sid or "conv-%d" % len(open(os.path.join(DIR, "requests")).readlines())
    if not os.path.exists(mark):
        fail("Not signed in. To authenticate without a browser, run:\n  grok login --device-code")
    if "--model" in argv and not argv[argv.index("--model") + 1].startswith("grok"):
        fail('Couldn\'t start session: "other" isn\'t allowed by allowed_models. Broaden the patterns or remove allowed_models, then try again.')
    ev("available_commands", tools=["web_search"], commands=["compact"])
    ev("thought", data="secret thinking")
    if "twice" in q:
        ev("text", data="Let me look.")
    for status in ("pending", "in_progress"):
        ev("tool_call", toolCallId="c1", title="web_search", kind="web_search", status=status, toolName="web_search", rawInput={"query": "rome weather"})
    ev("tool_call_update", toolCallId="c1", status="completed", content=[], rawOutput=None)
    if "slow" in q:
        time.sleep(2)
    if "quota" in q:
        fail("You have reached your weekly usage limit. It resets in 2 days.")
    if "cut" in q:
        sys.exit(0)
    if "touch" in q:
        print("permission required: Shell touch was not run, as a headless run cannot ask for approval", file=sys.stderr)
    text = f"GROK({q}) \x1b]0;owned\x07says hi."
    ev("text", data=text[:8])
    ev("text", data=text[8:])
    ev("usage", usage={"input_tokens": 1})
    ev("end", stopReason="end_turn", sessionId=sid, requestId="r1", cwd=os.getcwd(), num_turns=1)
else:
    print("FULL GROK " + " ".join(argv) + " claude-tools=" + os.environ.get("GROK_CLAUDE_MCPS_ENABLED", "on"))
