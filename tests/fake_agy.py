#!/usr/bin/python3 -I
"""A stand-in for Google's `agy` (events as in its docs, cli/headless). Its folder ($FAKE_AGY) holds: requests (one JSON line per
question), calls (every command line), signed_in (exists = signed in)."""
import json
import os
import signal
import sys
import time

DIR = os.environ["FAKE_AGY"]
argv = sys.argv[1:]
with open(os.path.join(DIR, "calls"), "a") as f:
    f.write(" ".join(argv) + "\n")
mark = os.path.join(DIR, "signed_in")


def ev(kind, /, cid="", **data):
    print(json.dumps({"event": kind, "conversation_id": cid, kind: data}), flush=True)


def stopped(n, _):
    with open(os.path.join(DIR, "stopped"), "a") as f:
        f.write(f"{n}\n")
    os._exit(128 + n)


if argv == ["login", "--status"]:
    sys.exit(0 if os.path.exists(mark) else 1)
elif argv == ["login"]:
    open(mark, "w").close()
elif argv == ["logout"]:
    os.remove(mark)
elif "--input-format" in argv:
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, stopped)
    q = json.loads(sys.stdin.readline())["message"]["content"]
    with open(os.path.join(DIR, "requests"), "a") as f:
        f.write(json.dumps({"q": q, "argv": argv, "cwd": os.getcwd()}) + "\n")
    cid = argv[argv.index("--conversation") + 1] if "--conversation" in argv else "conv-%d" % len(open(os.path.join(DIR, "requests")).readlines())
    if not os.path.exists(mark):
        print("Error: authentication required", file=sys.stderr)
        sys.exit(1)
    ev("init", cid, cwd=os.getcwd(), tools=["search_web"], permission_mode="request-review")
    ev("step_update", cid, step_index=1, state="ACTIVE", step_type="tool", tool_name="search_web", tool_info={"name": "search_web", "parameters": {"query": "rome weather"}})
    if "slow" in q:
        time.sleep(2)
    if "quota" in q:
        ev("result", cid, status="ERROR", response="", error="quota exceeded, resets in 2h")
        sys.exit(1)
    if "touch" in q:
        print("permission denied: run_command (allow it with command(touch))", file=sys.stderr)
    text = f"GEM({q}) \x1b]0;owned\x07says hi."
    ev("step_update", cid, step_index=3, state="ACTIVE", step_type="agent_response", text_delta=text[:8])
    ev("step_update", cid, step_index=3, state="DONE", step_type="agent_response", text_delta=text[8:])
    ev("result", cid, conversation_id=cid, status="SUCCESS", response=text, num_turns=1)
else:
    print("FULL AGY " + " ".join(argv))
