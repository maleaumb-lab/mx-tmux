#!/usr/bin/python3 -I
"""A stand-in for Mistral's `vibe` 3.2.9 (output lines, exit codes and messages as the real one gives them). Its folder ($FAKE_VIBE) holds:
requests (one JSON line per question), probes (the same, for a start with a budget of 0 tokens), signed_in (exists = signed in)."""
import json
import os
import signal
import sys
import time

DIR = os.environ["FAKE_VIBE"]
argv = sys.argv[1:]
mark = os.path.join(DIR, "signed_in")


def value(flag):
    return argv[argv.index(flag) + 1] if flag in argv else ""


def end(code, said=""):
    if said:
        print(said, file=sys.stderr)
    sys.exit(code)


def stopped(n, _):
    with open(os.path.join(DIR, "stopped"), "a") as f:
        f.write(f"{n}\n")
    os.write(2, b"Stopped: terminated\n")
    os._exit(3)


def entry(kind, **data):
    print(json.dumps({"id": kind, "sessionId": sid, "generationStatus": "completed", "type": kind, **data}), flush=True)


def says(role, text, outcome="committed"):
    entry("message", role=role, content=[{"type": "text", "text": text}], outcome=None if role == "user" else {"type": outcome})


def used(tool, summary, **state):
    entry("effect", title=tool, detail={"toolName": tool, "display": {"summary": summary}}, state=state)


if argv == ["--setup"]:
    open(mark, "w").close()
elif "-p" in argv:
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, stopped)
    q, probe = sys.stdin.read().strip(), value("--max-tokens") == "0"
    with open(os.path.join(DIR, "probes" if probe else "requests"), "a") as f:
        f.write(json.dumps({"q": q, "argv": argv, "files": os.listdir("."), "cwd": os.getcwd(), "key": os.environ.get("MISTRAL_API_KEY"),
                            "env": {k: v for k, v in os.environ.items() if k.startswith("VIBE_")}}) + "\n")
    print("Reading API keys from the macOS Keychain (set them as environment variables to skip this)", file=sys.stderr)
    if not os.path.exists(mark):
        end(1, "Error: Missing MISTRAL_API_KEY environment variable for mistral provider")
    if value("--model") not in ("", "mistral-large-4-0", "zai-glm-5-3"):
        end(1, f"Error: Unknown model: {value('--model')}. Available: mistral-large-4-0, zai-glm-5-3")
    if value("--resume") and (value("--model") or value("--thinking")):
        end(1, "Error: --model only applies to a new session")
    if probe:
        end(3, "Stopped: token_limit")
    sid = value("--resume") or "conv-%d" % len(open(os.path.join(DIR, "requests")).readlines())
    says("user", q)
    if "limit" in q:
        end(2, "Error: usage limit reached")
    if "endless" in q:
        end(3, "Stopped: turn_limit")
    if "offline" in q:
        end(2, "Error: All connection attempts failed")
    used("vibe.web_search", "Searching the web: 'rome weather'", status="completed",
         output={"sources": [{"title": "Rome \x1b[31mweather", "url": "https://example.com/rome"}, {"title": "x", "url": "file:///etc/passwd"}]})
    if "slow" in q:
        time.sleep(2)
    if "touch" in q:
        used("file_system.bash", "bash: touch", status="failed", error={"code": "tool_denied", "message": "Tool execution denied by approval policy"})
    says("assistant", "A DRAFT", "discarded")
    says("assistant", f"MIS({q}) \x1b]0;owned\x07says hi.")
else:
    print("FULL VIBE " + " ".join(argv) + " home=" + os.environ.get("VIBE_HOME", "own") + " key=" + os.environ.get("MISTRAL_API_KEY", "none"))
