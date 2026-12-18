"""Read usage snapshots from the active Codex hook's transcript, when available."""
import json
import math
import os
import tempfile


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
    with tempfile.NamedTemporaryFile(mode="w", dir=os.path.dirname(destination), delete=False) as output:
        json.dump(snapshot, output)
    os.replace(output.name, destination)
