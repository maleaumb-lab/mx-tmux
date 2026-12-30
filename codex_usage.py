"""Usage of Codex. save(): from the transcript of the tab whose hook runs, for that tab (context) and for the account (codex-usage.json, next to it).
codex_usage.py refresh <codex-usage.json> <codex>: asks Codex itself for the limits of the account (no message, no tokens); dashboard.sh runs it now
and then, so that they show without a Codex tab. Nobody signed in: the file goes, and the lines with it."""
import json
import math
import os
import select
import subprocess
import sys
import tempfile
import time


def records(path):
    if not isinstance(path, str) or not os.path.isfile(path):
        return
    try:
        with open(path, "rb") as source:
            size = source.seek(0, os.SEEK_END)
            source.seek(max(0, size - 512 * 1024))
            if source.tell():
                source.readline()
            lines = source.read().splitlines()
    except OSError:
        return
    for line in reversed(lines):
        try:
            event = json.loads(line)
            payload = event["payload"]
            if event["type"] == "event_msg" and payload["type"] == "token_count":
                yield event.get("timestamp") or "", payload
        except (ValueError, KeyError, TypeError):
            continue


def number(value, minimum, maximum):
    return type(value) in (int, float) and minimum <= value <= maximum


def save(path, destination):
    context, rates = None, {}
    for timestamp, data in records(path):
        info = data.get("info") or {}
        used = (info.get("last_token_usage") or {}).get("total_tokens")
        window = info.get("model_context_window")
        if context is None and number(window, 1, 1_000_000_000) and number(used, 0, window):
            context = math.floor(100 * used / window)
        limits = data.get("rate_limits") or {}
        if limits.get("limit_id") == "codex":
            for key in ("primary", "secondary"):
                limit = limits.get(key) or {}
                duration, percent, reset = (limit.get(k) for k in ("window_minutes", "used_percent", "resets_at"))
                if duration in (300, 10080) and duration not in rates and number(percent, 0, 100) and number(reset, 1, 1e12):
                    rates[duration] = {"used_percentage": percent, "resets_at": reset, "timestamp": timestamp}
        if context is not None and len(rates) == 2:
            break
    if context is None and not rates:
        return
    snapshot = {
        "context_window": {"used_percentage": context},
        "rate_limits": {"five_hour": rates.get(300), "seven_day": rates.get(10080)},
    }
    write(snapshot, destination)
    if rates:
        account = os.path.join(os.path.dirname(destination), "codex-usage.json")
        limits = {"five_hour": rates.get(300), "seven_day": rates.get(10080)}
        try:
            with open(account) as source:
                known = json.load(source)["rate_limits"]
        except (OSError, ValueError, KeyError, TypeError):
            known = {}
        for key in limits:      # the newest figure of each; the times are all UTC, as Codex writes them
            old = known.get(key)
            if old and (not limits[key] or old.get("timestamp", "") > limits[key]["timestamp"]):
                limits[key] = old
        write({"rate_limits": limits}, account)


def write(data, destination):
    with tempfile.NamedTemporaryFile(mode="w", dir=os.path.dirname(destination), delete=False) as output:
        json.dump(data, output)
    os.replace(output.name, destination)


def ask(binary, seconds=20):    # the "codex" limits of the account, as Codex's app server gives them; None: no answer
    server = subprocess.Popen([binary, "app-server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    try:
        def send(message):
            server.stdin.write(json.dumps(message).encode() + b"\n")
            server.stdin.flush()
        send({"id": 1, "method": "initialize", "params": {"clientInfo": {"name": "multitasktmux", "version": "1"}}})
        end, buffer = time.time() + seconds, b""
        while time.time() < end:
            if not select.select([server.stdout], [], [], 1)[0]:
                continue
            data = os.read(server.stdout.fileno(), 65536)
            if not data:
                return None
            *lines, buffer = (buffer + data).split(b"\n")
            for line in filter(None, lines):
                answer = json.loads(line)
                if answer.get("id") == 1:
                    send({"method": "initialized"})
                    send({"id": 2, "method": "account/rateLimits/read"})
                elif answer.get("id") == 2:
                    result = answer.get("result") or {}
                    return (result.get("rateLimitsByLimitId") or {}).get("codex") or result.get("rateLimits")
    except (OSError, ValueError):
        return None
    finally:
        server.kill()
        server.wait()


def refresh(destination, binary):
    status = subprocess.run([binary, "login", "status"], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=20)
    if "not logged in" in (status.stdout + status.stderr).lower():
        if os.path.exists(destination):
            os.unlink(destination)
        return
    answer = ask(binary)
    if not answer:              # no network, or an account without limits: what is known stays
        return
    now, limits = time.strftime("%Y-%m-%dT%H:%M:%S.000Z", time.gmtime()), {}
    for key in ("primary", "secondary"):
        limit = answer.get(key) or {}
        name = {300: "five_hour", 10080: "seven_day"}.get(limit.get("windowDurationMins"))
        if name and number(limit.get("usedPercent"), 0, 100) and number(limit.get("resetsAt"), 1, 1e12):
            limits[name] = {"used_percentage": limit["usedPercent"], "resets_at": limit["resetsAt"], "timestamp": now}
    write({"rate_limits": {k: limits.get(k) for k in ("five_hour", "seven_day")}}, destination)


if __name__ == "__main__" and sys.argv[1:2] == ["refresh"]:
    refresh(*sys.argv[2:4])
