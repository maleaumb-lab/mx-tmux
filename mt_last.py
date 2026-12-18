"""What a waiting tab wants, in one line, next to its state file.

state/<pane>.last = "<id>\\t<kind>\\t<text>\\t<probe>" (one line, written by the hooks before the state changes)
  id     changes with every write: a click only acts while the id it was drawn with is still the stored one
  kind   permission  a permission prompt that can be approved from outside (text = the command, or "Write notes.txt")
         ask         a prompt that needs the tab itself (plan approval, MCP dialog)
         question    the agent asks something (text = the last sentence of the question)
         answer      the agent finished (text = last meaningful line)
         git         the answer only asks to run ONE safe git command (text = that command, verbatim)
         sent        an action was applied from the bar (nothing left to click)
  probe  start of a shell command without blanks: it must still be on the tab's screen when "allow" is clicked
Everything here is text written by a model: one line, control characters stripped, never run through a shell."""
import os
import re
import shlex
import time
import unicodedata

ANSI = re.compile(r"\x1b(?:\[[0-9;?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\)?|[@-Z\\-_])")
NO_ALLOW = {"AskUserQuestion", "ExitPlanMode", "EnterPlanMode"}   # their first option is not a plain "Yes, once"


def state_dir():
    return os.environ.get("MT_STATE") or os.path.expanduser("~/.config/tmux-board/state")


def last_path(pane):
    return os.path.join(state_dir(), pane.lstrip("%") + ".last")


def sanitize(text, limit=200):
    """One line: no control or format characters (escape codes, bidi overrides, zero width), blanks collapsed, cut."""
    out = []
    for ch in ANSI.sub("", str(text)):
        cat = unicodedata.category(ch)
        if ch in "\t\n\r\v\f" or cat in ("Zs", "Zl", "Zp"):
            out.append(" ")
        elif cat[0] != "C":
            out.append(ch)
    line = " ".join("".join(out).split()).replace("\\", "∖")   # a backslash would be read as an escape by printf %b
    return line[:limit]


def put(pane, kind, text, probe=""):
    """Write the line (atomic). Returns the new id, "" when nothing could be written."""
    text = sanitize(text) or "?"
    probe = re.sub(r"\s+", "", sanitize(probe))[:24]
    lid = str(time.time_ns())
    target = last_path(pane)
    try:
        for name in os.listdir(os.path.dirname(target)):       # markers of actions applied to an older line
            if name.startswith(pane.lstrip("%") + ".applied."):
                os.remove(os.path.join(os.path.dirname(target), name))
        with open(target + ".tmp", "w") as fh:
            fh.write("\t".join([lid, kind, text, probe]).rstrip("\t") + "\n")
        os.replace(target + ".tmp", target)
    except OSError:
        return ""
    return lid


def read(pane):
    """(id, kind, text, probe) or None."""
    try:
        with open(last_path(pane)) as fh:
            f = fh.readline().rstrip("\n").split("\t")
    except OSError:
        return None
    if len(f) < 3 or not f[0] or not f[2]:
        return None
    return f[0], f[1], f[2], (f[3] if len(f) > 3 else "")


def clear(pane):
    base = last_path(pane)
    try:
        names = os.listdir(os.path.dirname(base))
    except OSError:
        return
    stem = pane.lstrip("%")
    for name in names:
        if name == stem + ".last" or name.startswith(stem + ".applied."):
            try:
                os.remove(os.path.join(os.path.dirname(base), name))
            except OSError:
                pass


# ---- what the line says -------------------------------------------------------------------------------------------
def permission_text(tool, tool_input):
    """(kind, text, probe) for a permission request: the command for a shell tool, else the tool and its target."""
    ti = tool_input if isinstance(tool_input, dict) else {}
    kind = "ask" if tool in NO_ALLOW else "permission"
    cmd = ti.get("command")
    if isinstance(cmd, list):
        cmd = [str(c) for c in cmd]
        cmd = cmd[2] if len(cmd) == 3 and cmd[0].split("/")[-1] in ("bash", "zsh", "sh") and cmd[1] in ("-lc", "-c") else " ".join(cmd)
    if isinstance(cmd, str) and cmd.strip():
        first = cmd.strip().splitlines()[0]
        return kind, cmd, first
    for key in ("file_path", "notebook_path", "path", "url", "query", "pattern", "skill", "description"):
        value = ti.get(key)
        if isinstance(value, str) and value.strip():
            if key.endswith("path"):
                value = os.path.basename(value.rstrip("/")) or value
            return kind, f"{tool} {value}".strip(), ""
    return kind, tool or "permission", ""


def _clean_line(line):
    line = re.sub(r"^\s*(?:#{1,6}\s+|>\s*|[-*+]\s+|\d+[.)]\s+)", "", line)
    line = re.sub(r"(\*\*|__|`)", "", line)
    return line.strip()


def last_line(text):
    """Last meaningful line of an answer: not blank, not a code fence, not a rule or a table border."""
    for raw in reversed(str(text or "").splitlines()):
        line = raw.strip()
        if not line or re.match(r"^(```|~~~)", line) or not re.search(r"\w", line):
            continue
        line = _clean_line(line)
        if line:
            return line
    return ""


def question_line(text):
    """Last sentence that asks something, taken from the last three lines (what the Stop hook looks at)."""
    tail = [l for l in str(text or "").strip().splitlines()[-3:] if "?" in l]
    if not tail:
        return last_line(text)
    line = _clean_line(tail[-1])
    line = line[: line.rindex("?") + 1]
    parts = re.split(r"(?<=[.!?:])\s+", line)
    return parts[-1].strip() or line


def tool_question(tool_input):
    """AskUserQuestion: the (last) question asked."""
    ti = tool_input if isinstance(tool_input, dict) else {}
    qs = ti.get("questions")
    if isinstance(qs, list):
        for q in reversed(qs):
            if isinstance(q, dict) and isinstance(q.get("question"), str) and q["question"].strip():
                return q["question"]
    for key in ("question", "prompt", "message"):
        if isinstance(ti.get(key), str) and ti[key].strip():
            return ti[key]
    return "question"


# ---- "only a git command is left" ----------------------------------------------------------------------------------
BAD = set(";&|`$<>(){}\\!*?[]~^#%\n\r\t")
NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*")                  # a remote: a configured name, never a URL or a folder
REF = re.compile(r"[A-Za-z0-9][A-Za-z0-9._/-]*")
PATHSPEC = re.compile(r"\.|[A-Za-z0-9_][A-Za-z0-9._/@+,= -]*")
# subcommand -> (long flags, short flags, options that take a value)
RULES = {
    "push": ({"--set-upstream", "--tags", "--follow-tags", "--dry-run", "--verbose", "--quiet", "--atomic"}, "unvq", {}),
    "pull": ({"--ff-only", "--ff", "--no-rebase", "--tags", "--prune", "--verbose", "--quiet"}, "pvq", {}),
    "fetch": ({"--all", "--prune", "--tags", "--dry-run", "--verbose", "--quiet"}, "ptvq", {}),
    "commit": ({"--all", "--signoff", "--verbose", "--quiet", "--allow-empty"}, "asvq", {"--message": "m"}),
    "add": ({"--all", "--update", "--verbose", "--dry-run"}, "Auvn", {}),
    "merge": ({"--ff-only", "--quiet", "--verbose", "--no-edit"}, "qv", {}),
    "tag": ({"--annotate"}, "a", {"--message": "m"}),
    "stash": ({"--include-untracked", "--keep-index", "--quiet"}, "ukq", {"--message": "m"}),
    "checkout": (set(), "b", {}),
    "switch": ({"--create"}, "c", {}),
}


def _ref_ok(ref):
    return bool(REF.fullmatch(ref)) and ".." not in ref and "//" not in ref and not ref.endswith(("/", ".", ".lock"))


def git_parse(cmd):
    """(subcommand, flags, values, positionals) when cmd is one git command this board may type, else None.
    Allowlist only: push, pull, fetch, commit -m, add, merge --ff-only, tag, stash, checkout/switch of a branch,
    each with a short list of harmless options. No force, no global option, no URL, no shell syntax, one line."""
    if not isinstance(cmd, str) or cmd != cmd.strip() or not (0 < len(cmd) <= 200):
        return None
    if cmd != sanitize(cmd, 400).replace("∖", "\\") or any(c in BAD for c in cmd) or not cmd.isprintable():
        return None
    try:
        tok = shlex.split(cmd, posix=True)
    except ValueError:
        return None
    if len(tok) < 2 or tok[0] != "git" or tok[1] not in RULES or any(t == "" for t in tok[2:]):
        return None
    sub, rest = tok[1], tok[2:]
    longs, shorts, valued = RULES[sub]
    if sub == "stash":
        verb = "push"
        if rest and not rest[0].startswith("-"):
            verb, rest = rest[0], rest[1:]
        if verb not in ("push", "pop", "apply", "list", "show"):
            return None
    flags, values, pos = set(), {}, []
    i = 0
    while i < len(rest):
        t = rest[i]
        i += 1
        if t == "--":
            if sub != "add":
                return None
            pos += rest[i:]
            break
        if t.startswith("--"):
            name, eq, value = t.partition("=")
            if name in valued:
                if not eq:
                    if i >= len(rest):
                        return None
                    value = rest[i]
                    i += 1
                values[name] = value
            elif name in longs and not eq:
                flags.add(name)
            else:
                return None
        elif t.startswith("-") and len(t) > 1:
            for j, ch in enumerate(t[1:]):
                if ch in valued.values():
                    if j != len(t) - 2 or i >= len(rest):   # -m takes the next word, and only as the last letter
                        return None
                    values["--message"] = rest[i]
                    i += 1
                elif ch in shorts:
                    flags.add("-" + ch)
                else:
                    return None
        else:
            pos.append(t)
    msg = values.get("--message")
    if msg is not None and (not msg.strip() or msg.startswith("-")):
        return None
    if sub in ("push", "pull", "fetch"):
        if len(pos) > 4 or (pos and not NAME.fullmatch(pos[0])) or not all(_ref_ok(r) for r in pos[1:]):
            return None
        if sub == "fetch" and "--all" in flags and pos:
            return None
    elif sub == "commit":
        if pos or msg is None:
            return None
    elif sub == "add":
        if not all(PATHSPEC.fullmatch(p) for p in pos) or not (pos or flags & {"--all", "--update", "-A", "-u"}):
            return None
    elif sub == "merge":
        if "--ff-only" not in flags or len(pos) != 1 or not _ref_ok(pos[0]):
            return None
    elif sub == "tag":
        if len(pos) > 2 or not all(_ref_ok(r) for r in pos) or (flags and msg is None) or (msg is not None and not pos):
            return None
    elif sub == "stash":
        if pos or (msg is not None and verb != "push") or (flags and verb != "push"):
            return None
        pos = [verb]
    else:   # checkout / switch: an existing branch, or a new one (-b / -c)
        new = bool(flags)
        if not all(_ref_ok(r) for r in pos) or len(pos) != 1 and not (new and len(pos) == 2):
            return None
    return sub, flags, values, pos


def git_ok(cmd):
    return git_parse(cmd) is not None


FENCE = re.compile(r"^\s*(```|~~~)")
SPAN = re.compile(r"`([^`\n]+)`")
BANG = re.compile(r"^\s*(?:[-*]\s+)?!\s*(git\s.*?)\s*$")
CUE = re.compile(r"\b(run|running|execute|type|enter|push|pull|please|you can|left|remaining|remains|lance[rz]?|ex[ée]cute[rz]?"
                 r"|tape[rz]?|reste|il suffit|à toi|a toi|pousse[rz]?)\b", re.I)
MORE = re.compile(r"\b(then|after that|afterwards|next|before|also|once|puis|ensuite|avant|aussi|apr[èe]s)\b", re.I)
NEG = re.compile(r"\b(not|never|no|without|was|were|did|didn|already|ran|pas|jamais|sans|d[ée]j[àa])\b|n't", re.I)
STEP = re.compile(r"^\s*\d+[.)]\s")
ITEM = re.compile(r"^\s*(?:\d+[.)]|[-*+])\s")


def git_request(text):
    """The one git command a finished answer asks the owner to run, or "" (when in doubt: "").
    The command is taken verbatim from a code span, a code block or a `! git ...` line; the message must name
    no other git command, ask no question, and say nothing after the request but a closing line or two."""
    if not isinstance(text, str) or not text.strip() or len(text) > 20000:
        return ""
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    found = []      # (index of the request line, index of the last line of the request, command, form)
    fence_at, block = None, []
    for i, raw in enumerate(lines + ["```"] if sum(1 for l in lines if FENCE.match(l)) % 2 else lines):
        if FENCE.match(raw):
            if fence_at is None:
                fence_at, block = i, []
                continue
            body = [b for b in block if b.strip()]
            for b in body:
                c = re.sub(r"^\s*(?:\$|!)\s*", "", b).strip()
                if c.startswith("git ") or c == "git":
                    if len(body) != 1:
                        return ""       # a block with more than the command: several steps
                    found.append((fence_at, i, c, "block"))
                elif re.match(r"^\s*[$!]", b):
                    return ""           # another command to run
            fence_at = None
        elif fence_at is not None:
            block.append(raw)
        else:
            m = BANG.match(raw)
            if m and "`" not in raw:
                found.append((i, i, m.group(1), "bang"))
                continue
            for sp in SPAN.finditer(raw):
                c = sp.group(1).strip()
                bare = re.sub(r"^!\s*", "", c)
                if bare.startswith("git ") or bare == "git":
                    found.append((i, i, bare, "bang" if bare != c else "span"))
                elif c.startswith("!"):
                    return ""           # another command to run
    if len({f[2] for f in found}) != 1:
        return ""
    start, end, cmd, form = found[-1]
    if not git_ok(cmd):
        return ""
    solid = [l for l in lines if l.strip()]
    if any("?" in l for l in solid[-3:]):
        return ""
    tail = [l for l in lines[end + 1:] if l.strip()]
    if len(tail) > 2 or any("`" in l or FENCE.match(l) or ITEM.match(l) for l in tail):
        return ""
    if form == "block":
        before = [l for l in lines[:start] if l.strip()]
        ask = before[-1] if before else ""
        if not (CUE.search(ask) or ask.rstrip().endswith(":")):
            return ""
    else:
        ask = lines[start]
        if len(SPAN.findall(ask)) > 1:
            return ""
        if form == "span":      # the sentence around the command must ask for it ("run ...", never "... was not run")
            marked = SPAN.sub(lambda sp: "\x00" if sp.group(1).strip() == cmd else " ", ask)
            here = [part for part in re.split(r"(?<=[.;:!])\s+", marked) if "\x00" in part]
            if len(here) != 1 or not CUE.search(here[0]) or NEG.search(here[0]):
                return ""
    if STEP.match(ask) or MORE.search(SPAN.sub(" ", ask)):
        return ""
    return cmd
