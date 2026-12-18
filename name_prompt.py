"""Builds the Haiku prompt for ✳ from Claude transcripts, and cleans Haiku's answer.

name_prompt.py prompt <transcript.jsonl>...   (each arg may be "label=path" for board mode)
name_prompt.py clean                          (reads Haiku's answer on stdin, prints one clean name)
"""
import json
import re
import sys

MAX_CHARS = 12000


def messages(path, limit):
    out = []
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                try:
                    e = json.loads(line)
                except ValueError:
                    continue
                if e.get("type") not in ("user", "assistant"):
                    continue
                c = (e.get("message") or {}).get("content")
                if isinstance(c, list):
                    c = " ".join(b.get("text", "") for b in c if isinstance(b, dict) and b.get("type") == "text")
                if isinstance(c, str) and c.strip() and not c.lstrip().startswith("<"):
                    out.append(f"{e['type']}: {c.strip()[:800]}")
    except OSError:
        return []
    if not out:
        return []
    return [out[0]] + out[-limit:] if len(out) > limit else out


def prompt(args):
    board = len(args) > 1 or (args and "=" in args[0])
    parts = []
    for a in args:
        label, _, path = a.rpartition("=")
        msgs = messages(path, 10 if board else 40)
        if msgs:
            parts.append((f"--- {label} ---\n" if label else "") + "\n".join(msgs))
    if not parts:
        sys.exit(3)          # nothing usable: never ask Haiku to invent a name
    body = "\n\n".join(parts)[-MAX_CHARS:]
    task = ("These are several parallel Claude Code sessions working on one overall task. "
            if board else "This is a Claude Code session. ")
    print(task + "Read it, work out the END GOAL, and reply with ONLY a 2-4 word title "
          "for it (Title Case, no quotes, no punctuation, no explanation).\n\n" + body)


def clean():
    for line in sys.stdin.read().splitlines():
        s = re.sub(r"^\s*(title|name)\s*:\s*", "", line.strip(), flags=re.I)
        s = re.sub(r"[\"'`*_#]", "", s).strip(" .:-")
        if s:
            words, out = s.split(), ""
            for w in words:
                if len(out) + len(w) + (1 if out else 0) > 32:
                    break
                out = f"{out} {w}".strip()
            print(out or s[:32])
            return


if __name__ == "__main__":
    prompt(sys.argv[2:]) if sys.argv[1] == "prompt" else clean()
