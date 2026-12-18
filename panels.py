"""Panels box: up to 3 panels stacked in one box. Each panel = a title + any shell command; the box shows its output.
The box is the old "CRM" cell (top centre in grid, third column in banner), now generic: link a panel to any private
workflow (a CRM, a task list, a deploy status, a script of yours) without touching this repo.

Config: ~/.config/multitasktmux/panels.json (outside the repo, `git pull` never resets it; MT_PANELS overrides the path)
  {"panels": [{"title": "Outreach", "cmd": "cd ~/work && ./status.sh", "refresh": 60,
               "compact_cmd": "cd ~/work && ./status.sh --short", "timeout": 15}, ...]}
  cmd          any shell command (zsh -c); its stdout is shown, ANSI colours are fine
  refresh      seconds between two runs, 5-3600, default 60 (the output is cached in between)
  compact_cmd  optional, used instead of cmd in the banner layout (small box)
  timeout      seconds, 1-120, default 15
  The command's environment has MT_COLS, MT_LINES (room left for this panel, 0 = no limit), MT_COMPACT (1 in the banner)
  and MT_PANEL (1..3).

python3 panels.py            print the box once (MT_COLS / MT_LINES = room available)
python3 panels.py --compact  the banner version
python3 panels.py --init     write a starter config (never overwrites)
python3 panels.py --check    say what is wrong with the config, if anything
No Claude and no network involved: only the commands you configured run."""
import hashlib, json, os, re, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HOME = Path.home()
CONF = Path(os.environ.get("MT_PANELS") or HOME / ".config/multitasktmux/panels.json")
STATE = Path(os.environ.get("MT_STATE") or HOME / ".config/tmux-board/state")
B, G, N, Y, BAD = "\033[1m", "\033[38;5;245m", "\033[0m", "\033[38;5;220m", "\033[38;5;203m"
MAX_PANELS = 3
STARTER = {
    "_help": "Up to 3 panels. cmd = any shell command, its output is shown. refresh = seconds (5-3600). Optional: "
             "compact_cmd (banner layout), timeout. The command gets MT_COLS, MT_LINES, MT_COMPACT in its environment.",
    "panels": [
        {"title": "Clock", "cmd": "date '+%A %d %B  %H:%M'", "refresh": 10},
        {"title": "Disk", "cmd": "df -h / | tail -1 | awk '{print $5\" used of \"$2}'", "refresh": 300},
        {"title": "Battery", "cmd": "pmset -g batt | grep -o '[0-9]*%[^;]*;[^;]*'", "refresh": 60},
    ],
}
vis = lambda s: len(re.sub(r"\033\[[0-9;]*m", "", s))
num = lambda k: int(os.environ[k]) if os.environ.get(k, "").isdigit() else 0


def clamp(v, lo, hi, default):
    try:
        return max(lo, min(hi, int(v)))
    except (TypeError, ValueError):
        return default


def load():
    """(panels, problem): panels = the usable ones (at most 3); problem = text for the user, or ''."""
    if not CONF.exists():
        return [], "missing"
    try:
        data = json.loads(CONF.read_text())
    except (OSError, ValueError) as e:
        return [], f"{CONF.name} is not valid JSON ({e})"
    raw = data.get("panels") if isinstance(data, dict) else None
    if not isinstance(raw, list):
        return [], f'{CONF.name} needs a "panels" list'
    out, notes = [], []
    for i, p in enumerate(raw, 1):
        if not isinstance(p, dict) or not str(p.get("cmd") or "").strip():
            notes.append(f"panel {i} has no cmd (skipped)")
            continue
        if len(out) == MAX_PANELS:
            notes.append(f"only the first {MAX_PANELS} panels are shown")
            break
        out.append({
            "n": len(out) + 1,
            "title": str(p.get("title") or f"Panel {len(out) + 1}"),
            "cmd": str(p["cmd"]),
            "compact_cmd": str(p.get("compact_cmd") or ""),
            "refresh": clamp(p.get("refresh"), 5, 3600, 60),
            "timeout": clamp(p.get("timeout"), 1, 120, 15),
        })
    return out, "; ".join(notes)


def fetch(p, compact, rows, cols):
    """Output of the panel's command: cached for `refresh` seconds per (command, room). Errors are cached too."""
    cmd = p["compact_cmd"] if compact and p["compact_cmd"] else p["cmd"]
    key = hashlib.md5(f"{cmd}|{int(compact)}|{rows}|{cols}".encode()).hexdigest()[:10]
    f = STATE / "panels" / f"{p['n']}-{key}.out"
    try:
        if time.time() - f.stat().st_mtime < p["refresh"]:
            return f.read_text()
    except OSError:
        pass
    env = dict(os.environ, MT_COLS=str(cols), MT_LINES=str(rows), MT_COMPACT=str(int(compact)), MT_PANEL=str(p["n"]),
               PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + os.environ.get("PATH", ""))
    try:
        r = subprocess.run(["/bin/zsh", "-c", cmd], capture_output=True, text=True, timeout=p["timeout"],
                           env=env, stdin=subprocess.DEVNULL, cwd=str(HOME))
        out = r.stdout
        if r.returncode and not out.strip():
            last = (r.stderr.strip().splitlines() or ["no output"])[-1]
            out = f"{BAD}⚠ exit {r.returncode}: {last}{N}"
    except subprocess.TimeoutExpired:
        out = f"{BAD}⚠ no answer after {p['timeout']} s{N}"
    except OSError as e:
        out = f"{BAD}⚠ {e}{N}"
    try:
        f.parent.mkdir(parents=True, exist_ok=True)
        tmp = f.with_suffix(".tmp"); tmp.write_text(out); tmp.replace(f)
        for old in f.parent.glob(f"{p['n']}-*.out"):   # one cache file per panel: a changed command or a resize leaves no litter
            if old != f:
                old.unlink(missing_ok=True)
    except OSError:
        pass
    return out


def allot(needs, avail):
    """Rows per panel: the short ones get what they need, the long ones share the rest equally; at least 1 each."""
    share, left = [0] * len(needs), avail
    for k, i in enumerate(sorted(range(len(needs)), key=lambda i: needs[i])):
        share[i] = min(needs[i], max(left // (len(needs) - k), 1))
        left -= share[i]
    return share


def render(panels, outs, rows, cols):
    bodies = []
    for o in outs:
        lines = o.rstrip().split("\n") if o.strip() else [f"{G}(no output){N}"]
        while lines and not lines[0].strip():
            lines.pop(0)
        bodies.append(lines)
    share = allot([len(b) for b in bodies], rows - len(panels)) if rows else [len(b) for b in bodies]
    out = []
    for p, b, s in zip(panels, bodies, share):
        out.append(f"{Y}{B} {p['title']}{N} {G}{'─' * max(2, min(cols, 100) - len(p['title']) - 3)}{N}")
        out += b if s >= len(b) else (b[:s - 1] + [f"{G} …{N}"] if s >= 2 else [f"{G} …{N}"])
    return out


def main():
    if "--init" in sys.argv:
        if CONF.exists():
            print(f"{CONF} exists, not touched"); return
        CONF.parent.mkdir(parents=True, exist_ok=True)
        CONF.write_text(json.dumps(STARTER, indent=2, ensure_ascii=False) + "\n")
        print(f"wrote {CONF}: edit the three panels, the box follows within 15 seconds"); return
    panels, problem = load()
    if "--check" in sys.argv:
        print(f"{len(panels)} panel(s) usable" + (f"; {problem}" if problem and problem != "missing" else "") +
              (f"; no file at {CONF}" if problem == "missing" else "")); return
    compact = "--compact" in sys.argv
    cols = (num("MT_COLS") or 100) if not compact else 36
    rows = num("MT_LINES")
    if compact and not rows:
        rows = 9
    if not panels:
        why = {"missing": "No panels yet.", "": "Nothing to show."}.get(problem, f"{BAD}{problem}{N}")
        print(f"{Y}{B} Panels{N}  {G}up to 3 boxes, each shows the output of a command{N}\n {why}\n"
              f" {G}python3 '{Path(__file__).resolve()}' --init{N}\n {G}writes {CONF}{N}")
        return
    with ThreadPoolExecutor(len(panels)) as ex:
        per = max(1, rows - len(panels)) // len(panels) if rows else 0
        outs = list(ex.map(lambda p: fetch(p, compact, per, cols), panels))
    print("\n".join(render(panels, outs, rows, cols)))
    if problem and problem != "missing":
        print(f"{G} {problem}{N}")


if __name__ == "__main__":
    main()
