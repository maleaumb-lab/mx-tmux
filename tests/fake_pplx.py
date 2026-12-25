#!/usr/bin/python3 -I
"""A stand-in for Perplexity's `perplexity` app (events as in its docs, automation/headless-exec.md). Its folder ($FAKE_PPLX) holds:
requests (one JSON line per question), calls (every command line), signed_in (exists = signed in)."""
import json
import os
import signal
import sys
import time

DIR = os.environ["FAKE_PPLX"]
argv = sys.argv[1:]
with open(os.path.join(DIR, "calls"), "a") as f:
    f.write(" ".join(argv) + "\n")
signed = os.path.exists(os.path.join(DIR, "signed_in"))
seq = 0


def ev(kind, /, **data):
    global seq
    seq += 1
    print(json.dumps({"schema_version": 1, "seq": seq, "type": kind, **data}), flush=True)


def fail(code, name, text):
    ev("error", error=text, code=name)
    sys.exit(code)


def stopped(n, _):
    with open(os.path.join(DIR, "stopped"), "a") as f:
        f.write(f"{n}\n")
    ev("turn.cancelled", turn_key="t1", by="exec")
    os._exit(128 + n)


if argv[:1] == ["login"]:
    open(os.path.join(DIR, "signed_in"), "w").close()
    print("Signed in")
elif argv == ["logout", "--account-only"]:      # the next account that signs in has a plan
    for name in ("signed_in", "no_access"):
        if os.path.exists(os.path.join(DIR, name)):
            os.remove(os.path.join(DIR, name))
elif argv == ["--json", "account", "status"]:
    print(json.dumps({"signed_in": signed, "email": "me@example.org" if signed else None, "capabilities": {"plan": {"tier": "Pro" if signed else None}, "computer": {
        "allowed": signed and not os.path.exists(os.path.join(DIR, "no_access"))}}}))
    sys.exit(0 if signed else 3)
elif argv == ["--json", "computer", "usage"]:
    none = os.path.exists(os.path.join(DIR, "no_usage"))
    print(json.dumps({"balance": {"kind": "credits", "credits": -1.24 if none else 50.0, "pool_depleted": False}, "included": None}))
elif argv[:2] == ["computer", "exec"]:
    if not signed:
        fail(3, "sign_in_required", "not signed in: run perplexity login first")
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, stopped)
    q = sys.stdin.read()
    resume = next((a.split("=", 1)[1] for a in argv if a.startswith("--resume=")), None)
    with open(os.path.join(DIR, "requests"), "a") as f:
        f.write(json.dumps({"q": q, "resume": resume, "argv": argv}) + "\n")
    n = len(open(os.path.join(DIR, "requests")).readlines())
    if "broke" in q:
        fail(9, "out_of_credits", "no credits")
    ev("session.started", thread_id=resume or f"thread-{n}", web_url="https://www.perplexity.ai/computer/tasks/x", target="cloud")
    ev("item.started", turn_key="t1", item={"id": "s", "kind": "step", "title": "Searching paris weather", "status": "running"})
    if "slow" in q:
        time.sleep(2)
    if "breaks" in q:
        ev("turn.failed", turn_key="t1", status="failed", error={"code": "x", "message": "the model gave up"})
        fail(1, "runtime_failed", "the model gave up")
    text = f"ECHO({q}) \x1b]0;owned\x07is sunny.[2]"
    ev("item.updated", turn_key="t1", item={"id": "a", "kind": "answer_markdown", "markdown": text[:9]})
    if "cut" in q:
        sys.exit(0)
    if "which" in q:
        ev("item.completed", turn_key="t1", item={"id": "a", "kind": "answer_markdown", "markdown": "I need one detail."})
        ev("interaction.requested", interaction_id="i", kind="questions", title="City", questions=[
            {"prompt": "Paris or Rome?", "options": [{"label": "Paris"}, {"label": "Rome"}]}])
        fail(5, "interaction_required", "the session needs input")
    ev("item.completed", turn_key="t1", item={"id": "a", "kind": "answer_markdown", "markdown": text})
    ev("item.completed", turn_key="t1", item={"id": "src", "kind": "sources", "sources": [
        {"number": 1, "title": "Unused page", "url": "https://example.org/unused"},
        {"number": 2, "title": "Used \x1b[31mpage", "url": "https://example.org/used"}]})
    ev("turn.completed", turn_key="t1", status="completed")
    ev("turn.usage", turn_key="t1", credits=12.5 * n, turn_credits=12.5, stable=True)
else:
    print("fake: " + " ".join(argv))
