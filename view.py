#!/usr/bin/python3 -I
"""File viewer: show a file (PDF, image, HTML page, Markdown, text, CSV...) in a pop-up browser window,
with a feedback box whose text is typed into the tab that opened the file.

  view.py open <file> [--pane %N] [--title T]   register the file, start the local server if needed; prints the URL.
                                                --pane defaults to $TMUX_PANE (where feedback goes). The window belongs
                                                to that tab: it shows when the tab is selected, a notification says so.
  view.py sync             show / hide the viewer windows after a change of tab or board (run by the tmux hooks)
  view.py show [pane]      show the viewer of that tab now, in front (Ctrl-b V)
  view.py last [pane]      open the most recent file the tab's last turn wrote (state/<pane>.produced, from the hooks)
  view.py list             registered files and their URLs
  view.py stop             ask the server to end now

The server listens on 127.0.0.1 only, on a free port, is started on demand, and ends by itself after 30 minutes
without a request (an open viewer asks every 2 s, so it lives as long as a window is open). State: state/view/.
MT_VIEW_NOOPEN=1: never open a window or an app (tests). MT_VIEW_IDLE / MT_VIEW_WAIT: seconds, for tests.
"""
import csv
import fcntl
import hmac
import html
import io
import json
import os
import queue
import re
import secrets
import shutil
import signal
import stat
import subprocess
import sys
import threading
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.realpath(__file__))
SELF = os.path.join(HERE, "view.py")
sys.path.insert(0, HERE)          # isolated Python omits the script directory
import agent                       # noqa: E402  (state_dir, tab_status, paste: the delivery rules of agent.py)

TEXT_MAX = 2 * 1024 * 1024         # inline text beyond this is cut
TABLE_MAX = 1024 * 1024            # a CSV larger than this is shown as text
TABLE_ROWS, TABLE_COLS = 2000, 60
FEEDBACK_MAX = 4000
IMAGES = {"png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp",
          "svg": "image/svg+xml", "bmp": "image/bmp", "ico": "image/x-icon", "avif": "image/avif"}
TEXT_EXT = set("txt log py js ts tsx jsx sh zsh bash css scss yml yaml toml ini cfg conf xml sql c h cpp hpp java go rs rb php "
               "swift kt tex bib srt vtt diff patch env r lua pl m mm".split())
# "Open in default app" is offered for document types only: never for something macOS would run
OPENABLE = set(IMAGES) | TEXT_EXT | set("pdf html htm md markdown csv tsv json heic tiff tif docx doc xlsx xls pptx ppt odt ods odp "
                                        "rtf pages numbers key epub mp3 wav m4a mp4 mov".split())
OPENABLE -= set("sh zsh bash py rb pl php js lua".split())


def view_dir():
    return os.path.join(agent.state_dir(), "view")


def vpath(name):
    return os.path.join(view_dir(), name)


def read_json(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def write_json(path, data):
    fd = os.open(path + ".tmp", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(data, f, indent=1)
    os.replace(path + ".tmp", path)


def clean(text):
    """No control characters (an escape sequence could end the bracketed paste early): keep newline and tab."""
    return "".join(c for c in text if c in "\n\t" or (ord(c) >= 32 and ord(c) != 127 and not 0x80 <= ord(c) < 0xa0))


def kind_of(path):
    ext = os.path.splitext(path)[1].lower().lstrip(".")
    if ext == "pdf":
        return "pdf"
    if ext in IMAGES:
        return "image"
    if ext in ("html", "htm"):
        return "html"
    if ext in ("md", "markdown"):
        return "markdown"
    if ext in ("csv", "tsv"):
        return "csv"
    if ext == "json":
        return "json"
    if ext in TEXT_EXT:
        return "text"
    try:                                           # unknown extension: text when its start decodes as UTF-8
        with open(path, "rb") as f:
            head = f.read(65536)
        if b"\0" in head:
            return "other"
        head.decode("utf-8", errors="strict" if len(head) < 65536 else "ignore")
        return "text"
    except (OSError, UnicodeDecodeError):
        return "other"


def human(n):
    for unit in ("B", "KB", "MB", "GB"):
        if n < 1024 or unit == "GB":
            return f"{n} B" if unit == "B" else f"{n:.1f} {unit}"
        n /= 1024


def short(path):
    home = os.path.expanduser("~")
    return "~" + path[len(home):] if path == home or path.startswith(home + os.sep) else path


def shown_path(entry):
    """Path the agent is told: relative to the folder it opened the file from, else absolute."""
    path, cwd = entry["path"], entry.get("cwd") or ""
    if cwd and path.startswith(cwd.rstrip(os.sep) + os.sep):
        return os.path.relpath(path, cwd)
    return path


# ---------------------------------------------------------------- Markdown (small built-in converter)
def esc(s):
    return html.escape(s, quote=True)


def md_inline(s):
    keep = []

    def stash(markup):
        keep.append(markup)
        return f"\0{len(keep) - 1}\0"

    def link(m):
        text, url = m.group(1), m.group(2)
        raw = html.unescape(url).strip().lower()
        if raw.startswith(("http://", "https://", "mailto:")):
            return stash(f'<a href="{url}" target="_blank" rel="noopener noreferrer">{text}</a>')
        return stash(f'<span class="nolink" title="{url}">{text}</span>')

    s = s.replace("\0", "")
    s = re.sub(r"(`+)(.+?)\1", lambda m: stash("<code>" + esc(m.group(2).strip()) + "</code>"), s)
    s = esc(s)
    s = re.sub(r"!\[([^\]]*)\]\(([^)\s]+)[^)]*\)", lambda m: stash(f'<span class="nolink" title="{m.group(2)}">[image: {m.group(1) or m.group(2)}]</span>'), s)
    s = re.sub(r"\[([^\]]+)\]\(([^)\s]+)[^)]*\)", link, s)
    s = re.sub(r"\bhttps?://[^\s<]+[^\s<.,;:!?)\]]", lambda m: stash(f'<a href="{m.group(0)}" target="_blank" rel="noopener noreferrer">{m.group(0)}</a>'), s)
    s = re.sub(r"\*\*(?!\s)(.+?)(?<!\s)\*\*", r"<strong>\1</strong>", s)
    s = re.sub(r"(?<!\w)__(?!\s)(.+?)(?<!\s)__(?!\w)", r"<strong>\1</strong>", s)
    s = re.sub(r"(?<![*\w])\*(?![\s*])(.+?)(?<![\s*])\*(?!\*)", r"<em>\1</em>", s)
    s = re.sub(r"(?<!\w)_(?![\s_])(.+?)(?<![\s_])_(?!\w)", r"<em>\1</em>", s)
    s = re.sub(r"~~(?!\s)(.+?)(?<!\s)~~", r"<del>\1</del>", s)
    return re.sub(r"\0(\d+)\0", lambda m: keep[int(m.group(1))], s)


LIST_RE = re.compile(r"^(\s*)([-*+]|\d{1,9}[.)])\s+(.*)$")
HR_RE = re.compile(r"^\s{0,3}([-*_])(\s*\1){2,}\s*$")
FENCE_RE = re.compile(r"^\s*(```+|~~~+)(.*)$")
SEP_RE = re.compile(r"^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$")


def md_cells(line):
    line = line.strip()
    if line.startswith("|"):
        line = line[1:]
    if line.endswith("|") and not line.endswith("\\|"):
        line = line[:-1]
    return [c.strip().replace("\\|", "|") for c in re.split(r"(?<!\\)\|", line)]


def md_list(items):
    out, stack = [], []
    for indent, ordered, text in items:
        tag = "ol" if ordered else "ul"
        while stack and indent < stack[-1][0]:
            out.append(f"</li></{stack.pop()[1]}>")
        if stack and indent == stack[-1][0] and tag != stack[-1][1]:     # "- a" then "1. b": a new list
            out.append(f"</li></{stack.pop()[1]}>")
        if stack and indent == stack[-1][0]:
            out.append("</li>")
        else:
            out.append(f"<{tag}>")
            stack.append((indent, tag))
        box = re.match(r"^\[([ xX])\]\s+(.*)$", text, re.S)
        if box:
            text = ("☑ " if box.group(1) != " " else "☐ ") + box.group(2)
        out.append("<li>" + md_inline(text))
    while stack:
        out.append(f"</li></{stack.pop()[1]}>")
    return "".join(out)


def markdown(text, depth=0):
    lines = text.replace("\r\n", "\n").replace("\r", "\n").expandtabs(4).split("\n")
    out, i, n = [], 0, len(lines)
    if depth == 0 and n > 2 and lines[0].strip() == "---":            # front matter
        for j in range(1, min(n, 200)):
            if lines[j].strip() in ("---", "..."):
                out.append('<pre class="front">' + esc("\n".join(lines[1:j])) + "</pre>")
                i = j + 1
                break
    while i < n:
        line = lines[i]
        if not line.strip():
            i += 1
            continue
        m = FENCE_RE.match(line)
        if m:
            fence, body = m.group(1), []
            i += 1
            while i < n and not lines[i].strip().startswith(fence[:3]):
                body.append(lines[i])
                i += 1
            i += 1
            out.append("<pre><code>" + esc("\n".join(body)) + "</code></pre>")
            continue
        m = re.match(r"^\s{0,3}(#{1,6})\s+(.*?)\s*#*\s*$", line)
        if m:
            h = len(m.group(1))
            out.append(f"<h{h}>{md_inline(m.group(2))}</h{h}>")
            i += 1
            continue
        if HR_RE.match(line):
            out.append("<hr>")
            i += 1
            continue
        if "|" in line and i + 1 < n and "-" in lines[i + 1] and SEP_RE.match(lines[i + 1]):
            head, aligns = md_cells(line), []
            for c in md_cells(lines[i + 1]):
                aligns.append("r" if c.endswith(":") and not c.startswith(":") else "c" if c.endswith(":") else "")
            i += 2
            rows = []
            while i < n and lines[i].strip() and "|" in lines[i]:
                rows.append(md_cells(lines[i]))
                i += 1

            def row(cells, tag):
                tds = []
                for k in range(len(head)):
                    cls = f' class="{aligns[k]}"' if k < len(aligns) and aligns[k] else ""
                    tds.append(f"<{tag}{cls}>{md_inline(cells[k]) if k < len(cells) else ''}</{tag}>")
                return "<tr>" + "".join(tds) + "</tr>"
            out.append('<div class="tablewrap"><table><thead>' + row(head, "th") + "</thead><tbody>"
                       + "".join(row(r, "td") for r in rows) + "</tbody></table></div>")
            continue
        if re.match(r"^\s{0,3}>", line):
            body = []
            while i < n and lines[i].strip() and (re.match(r"^\s{0,3}>", lines[i]) or body):
                body.append(re.sub(r"^\s{0,3}>\s?", "", lines[i]))
                i += 1
            out.append("<blockquote>" + (markdown("\n".join(body), depth + 1) if depth < 4 else esc("\n".join(body))) + "</blockquote>")
            continue
        if LIST_RE.match(line):
            items = []
            while i < n:
                m = LIST_RE.match(lines[i])
                if m:
                    items.append([len(m.group(1)), m.group(2)[0].isdigit(), m.group(3)])
                elif lines[i].strip() and lines[i].startswith(" "):
                    items[-1][2] += "\n" + lines[i].strip()
                elif not lines[i].strip() and i + 1 < n and (LIST_RE.match(lines[i + 1]) or lines[i + 1].startswith("  ")) and lines[i + 1].strip():
                    pass
                else:
                    break
                i += 1
            out.append(md_list(items))
            continue
        para = [line]
        i += 1
        while i < n and lines[i].strip() and not (FENCE_RE.match(lines[i]) or re.match(r"^\s{0,3}(#{1,6}\s|>)", lines[i])
                                                   or HR_RE.match(lines[i]) or LIST_RE.match(lines[i])):
            para.append(lines[i])
            i += 1
        out.append("<p>" + md_inline("\n".join(p.strip() for p in para)) + "</p>")
    return "\n".join(out)


# ---------------------------------------------------------------- content of one file
def read_text(path):
    with open(path, "rb") as f:
        data = f.read(TEXT_MAX + 1)
    cut = len(data) > TEXT_MAX
    return data[:TEXT_MAX].decode("utf-8", errors="replace"), cut


def table(text, tab):
    try:
        dialect = csv.excel_tab if tab else csv.Sniffer().sniff(text[:8192], delimiters=",;\t|")
    except csv.Error:
        dialect = csv.excel
    rows = []
    for r in csv.reader(io.StringIO(text), dialect):
        rows.append(r[:TABLE_COLS])
        if len(rows) > TABLE_ROWS:
            break
    if not rows:
        return ""
    more = len(rows) > TABLE_ROWS
    rows = rows[:TABLE_ROWS]
    out = ['<div class="tablewrap"><table class="csv"><thead><tr>' + "".join(f"<th>{esc(c)}</th>" for c in rows[0]) + "</tr></thead><tbody>"]
    for r in rows[1:]:
        out.append("<tr>" + "".join(f"<td>{esc(c)}</td>" for c in r) + "</tr>")
    out.append("</tbody></table></div>")
    if more:
        out.append(f'<p class="note">First {TABLE_ROWS} rows shown. Use "Open in default app" for the whole file.</p>')
    return "".join(out)


def card(title, text):
    return f'<div class="card"><strong>{esc(title)}</strong><p>{esc(text)}</p></div>'


def fragment(fid, entry, token):
    """(kind, html of the content area). Everything that comes from the file is escaped here."""
    path = entry["path"]
    try:
        st = os.stat(path)
    except OSError:
        return "gone", card("The file is no longer there", short(path))
    if not stat.S_ISREG(st.st_mode):
        return "gone", card("Not a regular file any more", short(path))
    kind = kind_of(path)
    v = st.st_mtime_ns
    raw = f"/raw/{fid}?t={urllib.parse.quote(token)}&v={v}"
    try:
        if kind == "pdf":
            return kind, f'<iframe class="doc" src="{raw}" title="PDF"></iframe>'
        if kind == "image":
            return kind, f'<div class="imgwrap"><img src="{raw}" alt="{esc(os.path.basename(path))}"></div>'
        if kind == "html":       # untrusted model output: opaque origin, no token in its URL
            return kind, f'<iframe class="doc page" sandbox="allow-scripts" src="/html/{fid}/{entry["key"]}?v={v}" title="HTML page"></iframe>'
        if kind == "other":
            return kind, card("No preview for this type", f'{human(st.st_size)}. Use "Open in default app" or "Save a copy".')
        text, cut = read_text(path)
        note = f'<p class="note">Only the first {human(TEXT_MAX)} are shown.</p>' if cut else ""
        if kind == "markdown":
            return kind, '<article class="md">' + markdown(text) + "</article>" + note
        if kind == "csv" and st.st_size <= TABLE_MAX:
            body = table(text, path.lower().endswith(".tsv"))
            if body:
                return kind, body
        if kind == "json" and not cut:
            try:
                text = json.dumps(json.loads(text), indent=2, ensure_ascii=False)
            except ValueError:
                pass
        return "text", '<pre class="text">' + esc(text) + "</pre>" + note
    except OSError as e:
        return "gone", card("Cannot read the file", e.strerror or str(e))


def meta_of(entry):
    try:
        st = os.stat(entry["path"])
    except OSError:
        return {"exists": False, "sig": "gone", "meta": "missing"}
    return {"exists": True, "sig": f"{st.st_mtime_ns}:{st.st_size}",
            "meta": f"{human(st.st_size)} · {time.strftime('%Y-%m-%d %H:%M:%S', time.localtime(st.st_mtime))}"}


PAGE = r"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer"><title>{{title}}</title>
<style>
:root{color-scheme:light dark;--bg:#fafaf8;--fg:#1c1c1a;--mute:#6b6b66;--line:#dddcd6;--panel:#fff;--code:#f1f0ec;--accent:#2f5fd0;--ok:#1d7a46;--bad:#b3261e;--glass:#ffffffe0;--hd:58px;--fb:170px}
@media (prefers-color-scheme:dark){:root{--bg:#161615;--fg:#e8e7e3;--mute:#9a9992;--line:#34342f;--panel:#1f1f1d;--code:#262624;--accent:#8aa8ff;--ok:#6fcf97;--bad:#ff8a80;--glass:#232321d9}}
*{box-sizing:border-box}
html,body{margin:0;background:var(--bg);color:var(--fg);font:15px/1.55 -apple-system,BlinkMacSystemFont,"Helvetica Neue",Helvetica,Arial,sans-serif}
header{position:sticky;top:0;z-index:5;display:flex;flex-wrap:wrap;gap:6px 14px;align-items:center;padding:8px 14px;background:var(--panel);border-bottom:1px solid var(--line)}
.id{min-width:0;flex:1 1 220px}
.name{font-weight:600;font-size:15px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.sub{color:var(--mute);font-size:12px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.acts{display:flex;flex-wrap:wrap;gap:6px;min-width:0}
button,a.btn{font:inherit;font-size:13px;color:var(--fg);background:transparent;border:1px solid var(--line);border-radius:6px;padding:4px 10px;cursor:pointer;text-decoration:none;white-space:nowrap}
button:hover,a.btn:hover{border-color:var(--mute)}
button:focus-visible,a.btn:focus-visible,textarea:focus-visible{outline:2px solid var(--accent);outline-offset:1px}
button[disabled]{opacity:.5;cursor:default}
#close{border-color:var(--mute)}
#bar{display:none;padding:6px 14px;font-size:13px;background:var(--code);border-bottom:1px solid var(--line)}
#bar.on{display:block}
main{padding:0 0 var(--fb)}
main.frame{padding:0}
iframe.doc{display:block;width:100%;height:calc(100vh - var(--hd));min-height:200px;border:0;background:var(--bg)}
iframe.page{background:#fff}
.imgwrap{padding:16px;text-align:center}
.imgwrap img{max-width:100%;height:auto;background:repeating-conic-gradient(#8882 0% 25%,transparent 0% 50%) 50%/16px 16px}
pre.text{margin:0;padding:16px;font:13px/1.5 ui-monospace,SFMono-Regular,Menlo,monospace;white-space:pre-wrap;overflow-wrap:anywhere;tab-size:4}
.md{max-width:820px;margin:0 auto;padding:18px 20px}
.md h1,.md h2,.md h3,.md h4{line-height:1.25;margin:1.4em 0 .5em}
.md h1{font-size:1.7em}.md h2{font-size:1.35em;border-bottom:1px solid var(--line);padding-bottom:.2em}.md h3{font-size:1.12em}
.md code,.md pre{font:13px/1.5 ui-monospace,SFMono-Regular,Menlo,monospace;background:var(--code);border-radius:4px}
.md code{padding:.1em .3em}.md pre{padding:10px 12px;overflow:auto}.md pre code{padding:0;background:none}
.md pre.front{color:var(--mute)}
.md blockquote{margin:1em 0;padding:0 14px;border-left:3px solid var(--line);color:var(--mute)}
.md a{color:var(--accent)}.md hr{border:0;border-top:1px solid var(--line);margin:1.6em 0}
.md li{margin:.2em 0}.nolink{border-bottom:1px dotted var(--mute)}
.tablewrap{overflow:auto;margin:1em 0}
table{border-collapse:collapse;font-size:13.5px}
th,td{border:1px solid var(--line);padding:4px 9px;text-align:left;vertical-align:top}
th{background:var(--code);font-weight:600}
td.r,th.r{text-align:right}td.c,th.c{text-align:center}
table.csv{font:12.5px/1.45 ui-monospace,SFMono-Regular,Menlo,monospace;margin:0 16px}
table.csv thead th{position:sticky;top:0}
.note{color:var(--mute);font-size:13px;padding:0 16px}
.card{max-width:520px;margin:48px auto;padding:18px 20px;background:var(--panel);border:1px solid var(--line);border-radius:10px}
.card p{margin:.4em 0 0;color:var(--mute);overflow-wrap:anywhere}
#fb{position:fixed;right:14px;bottom:14px;z-index:10;width:min(380px,calc(100vw - 28px));background:var(--glass);-webkit-backdrop-filter:blur(14px);backdrop-filter:blur(14px);border:1px solid var(--line);border-radius:12px;box-shadow:0 10px 34px #0006,0 1px 3px #0004;padding:8px 10px}
#fb.min{width:auto;border-radius:999px;padding:5px 6px 5px 14px}
#fb .top{display:flex;align-items:center;justify-content:space-between;gap:8px;font-size:13px;font-weight:600}
#fb .top button{border:0;padding:0 6px;font-size:16px;line-height:1.2;color:var(--mute)}
#fb textarea[disabled]{opacity:.6}
#fb textarea{display:block;width:100%;margin:6px 0;padding:7px 8px;font:inherit;font-size:14px;color:var(--fg);background:var(--bg);border:1px solid var(--line);border-radius:6px;resize:vertical;min-height:58px;max-height:40vh}
#fb .row{display:flex;align-items:center;gap:8px}
#fb .row span{flex:1;min-width:0;font-size:12.5px;color:var(--mute);overflow-wrap:anywhere}
#fb .row span.ok{color:var(--ok)}#fb .row span.bad{color:var(--bad)}
#send{background:var(--accent);border-color:var(--accent);color:var(--bg);font-weight:600}
#fb.min textarea,#fb.min .row{display:none}
</style></head>
<body data-id="{{id}}" data-token="{{token}}" data-sig="{{sig}}">
<header id="hd">
  <div class="id"><div class="name" title="{{name}}">{{shown}}</div><div class="sub" title="{{folder}}">{{folder}} · <span id="meta">{{meta}}</span></div></div>
  <div class="acts">
    <a class="btn" id="save" href="{{save}}" download="{{name}}">Save a copy</a>
    <button id="reveal" type="button">Reveal in Finder</button>
    {{openbtn}}
    <button id="close" type="button" title="Close this window">✕ Close</button>
  </div>
</header>
<div id="bar" role="status"></div>
<main id="content" class="{{mainclass}}">{{content}}</main>
<section id="fb" aria-label="Feedback">
  <div class="top"><label for="text">{{fbtitle}}</label><button id="min" type="button" title="Fold / unfold the box" aria-label="Fold or unfold the feedback box">–</button></div>
  <textarea id="text" rows="3" maxlength="4000" placeholder="{{placeholder}}"{{off}}></textarea>
  <div class="row"><span id="status" role="status">{{hint}}</span><button id="send" type="button"{{off}}>Send</button></div>
</section>
<script nonce="{{nonce}}">
(function(){
  var B=document.body, ID=B.dataset.id, T=B.dataset.token, sig=B.dataset.sig, fails=0, busy=false;
  var $=function(i){return document.getElementById(i)}, q='?t='+encodeURIComponent(T);
  function bar(t){var b=$('bar'); b.textContent=t||''; b.className=t?'on':''; sizes()}
  function sizes(){var r=document.documentElement.style;
    r.setProperty('--hd',($('hd').offsetHeight+$('bar').offsetHeight)+'px'); r.setProperty('--fb',($('fb').offsetHeight+24)+'px')}
  function post(what,body){return fetch('/api/'+what+'/'+ID,{method:'POST',headers:{'X-MT-Token':T,'Content-Type':'application/json'},body:JSON.stringify(body||{})}).then(function(r){return r.json()})}
  function status(t,c){var s=$('status'); s.textContent=t; s.className=c||''}
  function reload(){fetch('/content/'+ID+q).then(function(r){return r.json()}).then(function(d){
    var m=$('content'); m.className=d.frame?'frame':''; m.innerHTML=d.html; $('meta').textContent=d.meta; sig=d.sig})}
  var paused=false;
  window.mtVisible=function(v){paused=!v; if(v)tick()};      // the native viewer says when its panel is hidden
  function shut(){try{if(window.webkit&&webkit.messageHandlers&&webkit.messageHandlers.mt){webkit.messageHandlers.mt.postMessage('close'); return}}catch(e){} window.close()}
  function tick(){if(paused)return; fetch('/api/stat/'+ID+q).then(function(r){if(!r.ok)throw 0; return r.json()}).then(function(d){
      if(fails>=3)bar(''); fails=0; if(d.sig!==sig){sig=d.sig; reload()}
    }).catch(function(){if(++fails===3)bar('The viewer has stopped (it ends by itself when unused). Run "view.py open" on the file again.')})}
  setInterval(tick,2000);
  document.addEventListener('visibilitychange',function(){if(!document.hidden)tick()});
  var KEY='mt-view-draft-'+ID;
  function draft(v){try{if(v===undefined)return localStorage.getItem(KEY)||''; if(v)localStorage.setItem(KEY,v); else localStorage.removeItem(KEY)}catch(e){return ''}}
  if(!$('text').disabled)$('text').value=draft();
  $('text').addEventListener('input',function(){draft($('text').value)});
  if(window.EventSource){var es=new EventSource('/api/events/'+ID+q);                         // the window follows its tab
    es.onmessage=function(e){if(e.data==='close'){draft($('text').value); es.close(); shut()} else if(e.data==='reload')tick()}}
  $('close').onclick=function(){shut(); setTimeout(function(){bar('This window cannot be closed from the page: close it with Cmd+W.')},400)};
  $('reveal').onclick=function(){post('reveal').then(function(d){if(!d.ok)bar(d.msg)}).catch(function(){bar('Not done: the viewer has stopped.')})};
  if($('openapp'))$('openapp').onclick=function(){post('openapp').then(function(d){if(!d.ok)bar(d.msg)}).catch(function(){bar('Not done: the viewer has stopped.')})};
  $('min').onclick=function(){$('fb').classList.toggle('min'); sizes()};
  function follow(n){fetch('/api/job/'+n+q).then(function(r){return r.json()}).then(function(d){
      if(d.state==='waiting'){status(d.msg); setTimeout(function(){follow(n)},700); return}
      busy=false; $('send').disabled=false;
      if(d.state==='sent'){$('text').value=''; draft(''); status(d.msg,'ok')} else status(d.msg,'bad')
    }).catch(function(){busy=false; $('send').disabled=false; status('Not sent: the viewer has stopped.','bad')})}
  function send(){var t=$('text').value.trim(); if(!t||busy)return; busy=true; $('send').disabled=true; status('Sending…');
    post('feedback',{text:t}).then(function(d){if(d.job!==undefined)follow(d.job); else{busy=false; $('send').disabled=false; status(d.msg||'Not sent.','bad')}})
      .catch(function(){busy=false; $('send').disabled=false; status('Not sent: the viewer has stopped.','bad')})}
  $('send').onclick=send;
  $('text').addEventListener('keydown',function(e){if(e.key==='Enter'&&(e.metaKey||e.ctrlKey)){e.preventDefault(); send()}});
  if(window.ResizeObserver){var o=new ResizeObserver(sizes); o.observe($('fb')); o.observe($('hd'))}
  window.addEventListener('resize',sizes); sizes();
})();
</script>
</body></html>
"""


def page(fid, entry, token, label):
    path = entry["path"]
    name = os.path.basename(path)
    kind, content = fragment(fid, entry, token)
    info = meta_of(entry)
    ext = os.path.splitext(path)[1].lower().lstrip(".")
    tq = urllib.parse.quote(token)
    who = label or entry.get("pane") or ""
    values = {
        "title": esc(entry.get("title") or name), "name": esc(name), "shown": esc(entry.get("title") or name),
        "folder": esc(short(os.path.dirname(path))), "meta": esc(info["meta"]), "sig": esc(info["sig"]),
        "id": fid, "token": esc(token), "nonce": secrets.token_urlsafe(12),
        "save": f"/raw/{fid}?t={tq}&dl=1", "mainclass": "frame" if kind in ("pdf", "html") else "",
        "openbtn": '<button id="openapp" type="button">Open in default app</button>' if ext in OPENABLE else "",
        "fbtitle": esc(f"Feedback to {who}" if who else "Feedback"),
        "placeholder": "What should change? (Cmd+Enter sends)" if who else "This file was not opened from a board tab.",
        "off": "" if who else " disabled",
        "hint": esc(f"Typed into {who} as a message when it is idle." if who else "No tab to send to."),
    }
    values["content"] = content
    return re.sub(r"\{\{(\w+)\}\}", lambda m: values[m.group(1)], PAGE), values["nonce"]    # one pass: a file may contain "{{...}}"


# ---------------------------------------------------------------- server
class Server:
    def __init__(self):
        self.token = secrets.token_urlsafe(24)
        self.last = time.monotonic()        # monotonic: a sleeping Mac does not count as idle time
        self.jobs = {}
        self.lock = threading.Lock()
        self.idle = float(os.environ.get("MT_VIEW_IDLE") or 1800)
        self.wait = float(os.environ.get("MT_VIEW_WAIT") or 600)
        self.noopen = bool(os.environ.get("MT_VIEW_NOOPEN"))
        self.registry, self.reg_sig = {}, None
        self.httpd = None
        self.win = {}                       # id -> {"state": pending | shown | parked | closed, "live": n, "notified": t}
        self.queues = {}                    # id -> queues of the pages that listen (one per open window)
        self.launched = -1e9                # last time a window was asked for (its browser may still be starting)
        self.shell_seq = 0                  # native viewer app: changes whenever the list of its panels does
        self.shell_cv = threading.Condition(self.lock)
        self.app_pid, self.app_at = None, -1e9
        self.empty_since = time.monotonic()

    def window(self, fid):
        return self.win.setdefault(fid, {"state": "closed", "live": 0, "notified": 0.0})

    def push(self, fid, msg):
        for q in list(self.queues.get(fid, [])):
            q.put(msg)

    def live(self):
        return sum(w["live"] for w in self.win.values() if w.get("via") != "native")

    def panels(self, port):
        """What the native viewer app must show (lock held): one panel per file, visible or kept hidden."""
        out = []
        for fid, w in self.win.items():
            e = self.files().get(fid)
            if w.get("via") == "native" and w["state"] in ("shown", "parked") and isinstance(e, dict):
                out.append({"id": fid, "url": f"http://127.0.0.1:{port}/v/{fid}?t={urllib.parse.quote(self.token)}",
                            "frame": w.get("frame"), "visible": w["state"] == "shown",
                            "title": e.get("title") or os.path.basename(e.get("path", ""))})
        return out

    def changed(self):                      # lock held
        self.shell_seq += 1
        self.shell_cv.notify_all()

    def files(self):
        try:
            sig = os.stat(vpath("files.json")).st_mtime_ns
        except OSError:
            return {}
        if sig != self.reg_sig:
            data = read_json(vpath("files.json"), {})
            self.registry, self.reg_sig = (data if isinstance(data, dict) else {}), sig
        return self.registry

    def log(self, **row):
        row["time"] = time.strftime("%Y-%m-%d %H:%M:%S")
        with self.lock, open(vpath("feedback.log"), "a") as f:
            f.write(json.dumps(row, ensure_ascii=False) + "\n")

    def run_open(self, args):
        """open -R / open on a registered file. With MT_VIEW_NOOPEN the command is only written down."""
        if self.noopen:
            with open(vpath("open.log"), "a") as f:
                f.write(" ".join(args) + "\n")
            return True
        return subprocess.run(["/usr/bin/open"] + args, capture_output=True).returncode == 0

    def feedback(self, n, fid, entry, text):
        pane, socket = entry.get("pane") or "", entry.get("socket") or None
        shown = clean(shown_path(entry)).replace("\n", " ")
        deadline = time.monotonic() + self.wait

        def end(state, msg, label=""):
            self.jobs[n] = {"state": state, "msg": msg}
            self.log(id=fid, pane=pane, tab=label, path=entry["path"], result=state, detail=msg, text=text)
        if not pane:
            return end("failed", "Not sent: this file was not opened from a board tab.")
        while True:
            status, label = agent.tab_status(pane, socket)
            tab = label or pane
            if status == "gone":
                return end("failed", f"Not sent: the tab that opened this file ({pane}) is closed.")
            if status == "shell":
                return end("failed", f"Not sent: {tab} is back at a shell prompt (its agent has quit). Nothing was typed.", label)
            if status == "idle":
                agent.paste(pane, socket, f"mt-view-{n}", f"Feedback on {shown}: {text}")
                return end("sent", f"Sent to {tab}.", label)
            why = {"permission": f"{tab} waits on a permission prompt: answer it first",
                   "copy-mode": f"{tab} is in copy mode (scrolled back)"}.get(status, f"{tab} is working")
            if time.monotonic() > deadline:
                return end("failed", f"Not sent: {why}, and it did not become idle within {int(self.wait)} s. Nothing was typed.", label)
            self.jobs[n] = {"state": "waiting", "msg": f"{why}. Will send when it is idle…"}
            self.last = time.monotonic()                # a waiting feedback keeps the server alive
            time.sleep(1)

    def watch(self):
        while True:
            time.sleep(min(5.0, max(0.2, self.idle / 4)))
            mine = read_json(vpath("server.json"), {}).get("pid") == os.getpid()
            now = time.monotonic()
            if not self.noopen and self.live() == 0 and now - self.empty_since > 5 and now - self.launched > 20:
                quit_browser()                          # no window left: the viewer's own Chrome goes, and its Dock icon
            if any(w["state"] == "shown" and w.get("via") == "native" for w in self.win.values()):
                self.last = now                         # a panel on screen keeps the server alive (a hidden one does not)
            if not mine or now - self.last > self.idle:
                self.httpd.shutdown()
                return


class Handler(BaseHTTPRequestHandler):
    server_version = "mt-view"
    sys_version = ""
    S = None

    def log_message(self, *args):
        pass

    def send(self, code, body=b"", ctype="text/plain; charset=utf-8", headers=()):
        if isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        for k, v in headers:
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def send_json(self, data, code=200):
        self.send(code, json.dumps(data), "application/json")

    def origin(self):
        port = self.server.server_address[1]
        return [f"http://127.0.0.1:{port}", f"http://localhost:{port}"]

    def host_ok(self):          # a page of another site that resolves its name to 127.0.0.1 is refused
        return ("http://" + (self.headers.get("Host") or "")) in self.origin()

    def token_ok(self, given):
        return bool(given) and hmac.compare_digest(given.encode(), self.S.token.encode())

    def entry(self, fid):
        if not re.fullmatch(r"[0-9a-f]{16}", fid or ""):
            return None
        e = self.S.files().get(fid)
        return e if isinstance(e, dict) and isinstance(e.get("path"), str) and isinstance(e.get("key"), str) else None

    def do_GET(self):
        S = self.S
        if not self.path.startswith("/api/shell"):       # the viewer app waiting for orders is not a use of the server
            S.last = time.monotonic()
        if not self.host_ok():
            return self.send(403, "forbidden")
        url = urllib.parse.urlsplit(self.path)
        parts = url.path.split("/")[1:]                  # never unquoted: an id is 16 hex digits, nothing else matches
        query = urllib.parse.parse_qs(url.query)
        if len(parts) == 3 and parts[0] == "html":       # the previewed page: its own key, not the server token
            e = self.entry(parts[1])
            if not e or not hmac.compare_digest(parts[2].encode(), e["key"].encode()):
                return self.send(404, "not found")
            return self.raw(e, "text/html; charset=utf-8", [("Content-Security-Policy", "sandbox allow-scripts")])
        if not self.token_ok((query.get("t") or [""])[0]):
            return self.send(403, "forbidden")
        if parts == ["ping"]:
            return self.send(200, "mt-view 3")
        if parts == ["api", "shell"]:                    # the native viewer app: answers when its panels change, or after 20 s
            try:
                seq, pid = int((query.get("seq") or ["-1"])[0]), int((query.get("app") or ["0"])[0])
            except ValueError:
                return self.send(400, "bad request")
            with S.lock:
                now = time.monotonic()
                if S.app_pid not in (None, pid) and now - S.app_at < 5:      # one app only: a second one is sent away
                    return self.send_json({"seq": S.shell_seq, "quit": True, "panels": []})
                S.app_pid, S.app_at, until = pid, now, now + 20
                while S.shell_seq == seq and time.monotonic() < until and S.panels(0):
                    S.shell_cv.wait(1)
                    S.app_at = time.monotonic()
                panels = S.panels(self.server.server_address[1])
                return self.send_json({"seq": S.shell_seq, "quit": not panels, "panels": panels})
        if parts == ["api", "shellinfo"]:
            return self.send_json({"app": time.monotonic() - S.app_at < 4})
        if parts == ["api", "windows"]:                  # for view.py sync: the windows that exist or wait
            with S.lock:
                return self.send_json({k: dict(w) for k, w in S.win.items() if w["state"] != "closed"})
        if len(parts) == 3 and parts[:2] == ["api", "job"]:
            return self.send_json(S.jobs.get(parts[2]) or {"state": "failed", "msg": "Not sent: unknown request."})
        e = self.entry(parts[-1]) if len(parts) in (2, 3) else None
        if not e:
            return self.send(404, "not found")
        fid = parts[-1]
        if parts[:-1] == ["v"]:
            label = agent.tab_status(e["pane"], e.get("socket") or None)[1] if e.get("pane") else ""
            body, nonce = page(fid, e, S.token, label)
            csp = (f"default-src 'none'; script-src 'nonce-{nonce}'; style-src 'unsafe-inline'; img-src 'self'; frame-src 'self'; "
                   "connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'")
            return self.send(200, body, "text/html; charset=utf-8", [("Content-Security-Policy", csp)])
        if parts[:-1] == ["content"]:
            kind, body = fragment(fid, e, S.token)
            return self.send_json(dict(meta_of(e), html=body, frame=kind in ("pdf", "html")))
        if parts[:-1] == ["api", "stat"]:
            return self.send_json(meta_of(e))
        if parts[:-1] == ["api", "events"]:
            return self.events(fid)
        if parts[:-1] == ["raw"]:
            kind = kind_of(e["path"])
            ext = os.path.splitext(e["path"])[1].lower().lstrip(".")
            if query.get("dl"):
                name = os.path.basename(e["path"])
                disp = "attachment; filename*=UTF-8''" + urllib.parse.quote(name)
                return self.raw(e, "application/octet-stream", [("Content-Disposition", disp), ("Content-Security-Policy", "sandbox")])
            if kind == "pdf":                             # the browser's own viewer: no script of the file runs in this origin
                return self.raw(e, "application/pdf", [])
            if kind == "image":                           # sandbox: an SVG opened directly could not run its scripts here
                return self.raw(e, IMAGES[ext], [("Content-Security-Policy", "sandbox; default-src 'none'; style-src 'unsafe-inline'")])
            return self.send(404, "not found")            # other types are never served inline from this origin
        return self.send(404, "not found")

    def events(self, fid):
        """Kept open by a viewer page: says that its window exists, and carries "close" / "reload" to it."""
        S, q = self.S, queue.Queue()
        with S.lock:
            w = S.window(fid)
            w["live"] += 1
            w["launch"] = 0
            if w.get("via") == "native":         # a panel of the viewer app: shown and hidden by the app, not by the page
                pass
            elif w["state"] == "parked":         # its tab was left while the window was still starting
                q.put("close")
            else:
                w["state"] = "shown"
            S.queues.setdefault(fid, []).append(q)
        try:
            self.send_response(200)
            for k, v in (("Content-Type", "text/event-stream"), ("Cache-Control", "no-store"), ("X-Content-Type-Options", "nosniff")):
                self.send_header(k, v)
            self.end_headers()
            self.wfile.write(b": open\n\n")
            while True:
                self.wfile.flush()
                try:
                    msg = q.get(timeout=2)
                except queue.Empty:
                    msg = None
                if w["state"] == "shown":
                    S.last = time.monotonic()                # a window on screen keeps the server alive
                self.wfile.write(f"data: {msg}\n\n".encode() if msg else b": ping\n\n")
        except OSError:
            pass
        finally:
            with S.lock:
                S.queues[fid].remove(q)
                w["live"] -= 1
                if w["live"] <= 0 and w["state"] == "shown" and w.get("via") != "native":     # not hidden by us: the owner closed it
                    w["state"] = "closed"
                if S.live() == 0:
                    S.empty_since = time.monotonic()

    def raw(self, e, ctype, headers):
        try:
            real = os.path.realpath(e["path"])
            fd = os.open(real, os.O_RDONLY | os.O_NONBLOCK)
        except OSError:
            return self.send(404, "not found")
        with os.fdopen(fd, "rb") as f:
            st = os.fstat(f.fileno())
            if not stat.S_ISREG(st.st_mode):
                return self.send(404, "not found")
            self.send_response(200)
            for k, v in [("Content-Type", ctype), ("Content-Length", str(st.st_size)), ("Cache-Control", "no-store"),
                         ("X-Content-Type-Options", "nosniff"), ("Referrer-Policy", "no-referrer")] + list(headers):
                self.send_header(k, v)
            self.end_headers()
            left = st.st_size
            while left > 0:
                chunk = f.read(min(65536, left))
                if not chunk:
                    break
                try:
                    self.wfile.write(chunk)
                except OSError:
                    break
                left -= len(chunk)

    def do_POST(self):
        S = self.S
        S.last = time.monotonic()
        if not self.host_ok() or (self.headers.get("Origin") or "") not in self.origin():
            return self.send(403, "forbidden")
        if not self.token_ok(self.headers.get("X-MT-Token") or ""):
            return self.send(403, "forbidden")
        try:
            size = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            size = -1
        if size < 0 or size > 64 * 1024:
            return self.send(413, "too large")
        try:
            body = json.loads(self.rfile.read(size) or b"{}")
        except ValueError:
            body = None
        if not isinstance(body, dict):
            return self.send(400, "bad request")
        parts = urllib.parse.urlsplit(self.path).path.split("/")[1:]
        if parts == ["api", "stop"]:
            self.send_json({"ok": True})
            threading.Thread(target=self.server.shutdown, daemon=True).start()
            return
        e = self.entry(parts[2]) if len(parts) == 3 and parts[0] == "api" else None
        if not e:
            return self.send(404, "not found")
        fid, what = parts[2], parts[1]
        if what == "feedback":
            text = clean(str(body.get("text") or "")).strip()[:FEEDBACK_MAX]
            if not text:
                return self.send_json({"msg": "Not sent: empty."})
            with S.lock:
                n = str(len(S.jobs) + 1)
                S.jobs[n] = {"state": "waiting", "msg": "Sending…"}
            threading.Thread(target=S.feedback, args=(n, fid, e, text), daemon=True).start()
            return self.send_json({"job": n})
        if what == "pending":           # view.py open: the file is ready; is a window on it, should a notification go
            with S.lock:
                w, now = S.window(fid), time.time()
                live = w["state"] == "shown" if w.get("via") == "native" else w["live"] > 0
                if not live and w["state"] != "parked":
                    w["state"] = "pending"
                notify = not live and now - w["notified"] > 60
                if notify:
                    w["notified"] = now
            S.push(fid, "reload")
            return self.send_json({"live": live, "notify": notify})
        if what == "shell":             # native viewer: {"show": true, "frame": [x, y, w, h]} | {"show": false} | {"closed": true}
            frame = body.get("frame")
            if not (frame is None or (isinstance(frame, list) and len(frame) == 4 and all(isinstance(v, (int, float)) for v in frame))):
                return self.send(400, "bad request")
            with S.lock:
                w = S.window(fid)
                if body.get("closed"):          # from the app: the owner closed the panel
                    if w.get("via") == "native":
                        w["state"] = "closed"
                elif body.get("show"):
                    w.update(state="shown", via="native", frame=frame, launch=0)
                elif w.get("via") == "native" and w["state"] == "shown":
                    w["state"] = "parked"
                S.changed()
                return self.send_json({"ok": True, "app": time.monotonic() - S.app_at < 4})
        if what == "park":              # its tab is not selected any more: the window goes, and comes back with the tab
            with S.lock:
                S.window(fid)["state"] = "parked"
            S.push(fid, "close")
            return self.send_json({"ok": True})
        if what == "launch":            # a window is being opened: its browser may take a few seconds to start
            S.launched = time.monotonic()
            with S.lock:
                S.window(fid).update(state="pending", launch=time.time(), via="chrome")
                S.changed()
            return self.send_json({"ok": True})
        if what in ("reveal", "openapp"):
            real = os.path.realpath(e["path"])
            if not os.path.isfile(real):
                return self.send_json({"ok": False, "msg": "Not done: the file is no longer there."})
            if what == "openapp" and os.path.splitext(real)[1].lower().lstrip(".") not in OPENABLE:
                return self.send_json({"ok": False, "msg": "Not done: this type is not opened from the viewer. Use Reveal in Finder."})
            ok = S.run_open((["-R"] if what == "reveal" else []) + [real])
            return self.send_json({"ok": ok, "msg": "" if ok else "Not done: macOS refused to open it."})
        return self.send(404, "not found")


def cmd_serve(_):
    os.makedirs(view_dir(), mode=0o700, exist_ok=True)
    S = Handler.S = Server()
    httpd = S.httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)     # loopback only, a free port
    httpd.daemon_threads = True
    write_json(vpath("server.json"), {"pid": os.getpid(), "port": httpd.server_address[1], "token": S.token, "noopen": S.noopen})
    signal.signal(signal.SIGTERM, lambda *_: threading.Thread(target=httpd.shutdown, daemon=True).start())
    threading.Thread(target=S.watch, daemon=True).start()
    try:
        httpd.serve_forever(poll_interval=0.2)
    finally:
        httpd.server_close()
        if not S.noopen:
            quit_browser(wipe=True)
        if read_json(vpath("server.json"), {}).get("pid") == os.getpid():
            try:
                os.remove(vpath("server.json"))
            except OSError:
                pass
    return 0


# ---------------------------------------------------------------- command line
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))      # never through a proxy


def call(info, path, post=None, timeout=3):
    """One request to the running server. -> (status, text), or (0, '') when nobody answers."""
    base = f"http://127.0.0.1:{info['port']}"
    if post is None:
        req = urllib.request.Request(f"{base}{path}{'&' if '?' in path else '?'}t={urllib.parse.quote(info['token'])}")
    else:
        req = urllib.request.Request(base + path, data=json.dumps(post).encode(), method="POST",
                                     headers={"X-MT-Token": info["token"], "Origin": base, "Content-Type": "application/json"})
    try:
        with OPENER.open(req, timeout=timeout) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, ""
    except (OSError, ValueError):
        return 0, ""


def running():
    info = read_json(vpath("server.json"), {})
    if isinstance(info, dict) and isinstance(info.get("port"), int) and isinstance(info.get("token"), str):
        if call(info, "/ping") == (200, "mt-view 3"):     # an older server (before an update) is replaced
            if info.get("noopen"):                        # a test server: nothing started for it opens a window either,
                os.environ["MT_VIEW_NOOPEN"] = "1"        # whatever environment the command runs in (a tmux hook)
            return info
    return None


def ensure_server():
    info = running()
    if info:
        return info
    try:
        os.remove(vpath("server.json"))
    except OSError:
        pass
    with open(vpath("server.log"), "a") as log:
        subprocess.Popen(["/usr/bin/python3", "-I", SELF, "_serve"], stdin=subprocess.DEVNULL, stdout=log, stderr=log,
                         start_new_session=True, cwd="/")
    for _ in range(100):
        time.sleep(0.05)
        info = running()
        if info:
            return info
    sys.exit(f"view: the viewer server did not start (see {vpath('server.log')})")


def settings():
    """(enabled, browser, place, show)"""
    r = subprocess.run([os.path.join(HERE, "settings.sh"), "get-many", "view.enabled", "view.browser", "view.place", "view.show"], capture_output=True, text=True)
    got = [g.strip() for g in ((r.stdout.split("\n") if r.returncode == 0 else []) + [""] * 4)[:4]]
    noopen = bool(os.environ.get("MT_VIEW_NOOPEN"))       # tests: Chrome counts as installed, nothing is started anyway
    return (got[0] != "false", pick_browser(got[1], bool(viewer_app()), bool(chrome_app()) or noopen),
            got[2] if got[2] in ("tab", "window", "free") else "tab", got[3] if got[3] in ("tab", "board", "always") else "tab")


def viewer_app():
    """The native viewer (app/viewer/build.sh), if installed. Tests: only the one MT_VIEWER_APP names."""
    app = os.environ.get("MT_VIEWER_APP") or ("" if os.environ.get("MT_VIEW_NOOPEN") else os.path.expanduser("~/Applications/MultitaskTmux Viewer.app"))
    return app if app and os.access(os.path.join(app, "Contents", "MacOS", "MultitaskTmuxViewer"), os.X_OK) else None


def pick_browser(setting, has_app, has_chrome):
    """What shows a viewer: "native" (the viewer app: floats over the terminal, full screen included, never takes the
    keyboard), "chrome" (the viewer's own Chrome) or "default" (a tab of the default browser).
    setting: auto (native, else chrome, else default) | native | chrome | default; a missing one falls to the next."""
    order = {"native": ["native", "chrome"], "chrome": ["chrome"], "default": []}.get(setting, ["native", "chrome"])
    have = {"native": has_app, "chrome": has_chrome}
    return next((b for b in order if have[b]), "default")


def decide(show, state, live, selected, on_screen):
    """What view.py sync does with one viewer window: "show", "park" (hide it until its tab comes back) or None.
    show: the setting (tab | board | always). state: pending (opened by the agent, not seen yet) | shown | parked.
    live: a window exists. selected: its tab is the selected pane of a board on screen. on_screen: its board is on screen."""
    want = show == "always" or (show == "board" and on_screen) or (show == "tab" and selected)
    if want and not live and state in ("pending", "parked"):
        return "show"
    if not want and live:
        return "park"
    return None


def chrome_app():
    return next((p for p in ("/Applications/Google Chrome.app", os.path.expanduser("~/Applications/Google Chrome.app")) if os.path.isdir(p)), None)


def browser_pids():
    """The viewer's own Chrome (the one started on state/view/chrome), never the owner's: main process ids."""
    mark = "--user-data-dir=" + vpath("chrome")
    out = subprocess.run(["/bin/ps", "-axww", "-o", "pid=,command="], capture_output=True, text=True).stdout
    pids = []
    for line in out.splitlines():
        pid, _, cmd = line.strip().partition(" ")
        if (mark + " ") in (cmd + " ") and "--type=" not in cmd and "Google Chrome" in cmd and pid.isdigit():
            pids.append(int(pid))
    return pids


def quit_browser(wipe=False):
    """Ends the viewer's own Chrome (a plain TERM: it quits cleanly). wipe: also removes its profile folder."""
    try:
        for pid in browser_pids():
            os.kill(pid, signal.SIGTERM)
        if wipe:
            for _ in range(40):
                if not browser_pids():
                    break
                time.sleep(0.1)
            d = vpath("chrome")
            if not browser_pids() and os.path.basename(d) == "chrome" and os.path.basename(os.path.dirname(d)) == "view":
                shutil.rmtree(d, ignore_errors=True)
    except OSError:
        pass


MIN_W, MIN_H, TITLE_BAR = 560, 640, 28


def place_rect(mode, window, pane, screens, min_w=MIN_W, min_h=MIN_H, title=TITLE_BAR, full=()):
    """Where the viewer window goes, in screen points from the top-left of the main display: (x, y, w, h).
    window: the Terminal window (x, y, w, h). pane: (left, top, width, height, columns, rows), the tab inside the
    terminal's character grid. screens: usable areas [(x, y, w, h), ...]. mode: tab (over that tab) | window.
    full: whole screens [(x, y, w, h), ...]: a Terminal window that covers one exactly is in full screen, it has no
    title bar and the whole screen is usable."""
    wx, wy, ww, wh = window
    whole = next((f for f in full if all(abs(a - b) <= 2 for a, b in zip(f, window))), None)
    if whole:
        title, screens = 0, [tuple(whole)]
    x, y, w, h = wx, wy, ww, wh
    if mode == "tab" and pane and pane[4] > 0 and pane[5] > 0:
        left, top, cols, rows, all_cols, all_rows = pane
        cw, ch = ww / all_cols, max(0, wh - title) / all_rows          # one character cell
        x, y, w, h = wx + left * cw, wy + title + top * ch, cols * cw, rows * ch
    w, h = max(w, min_w), max(h, min_h)                                 # grown from the top-left corner
    cx, cy = wx + ww / 2, wy + wh / 2
    screen = next((s for s in screens if s[0] <= cx < s[0] + s[2] and s[1] <= cy < s[1] + s[3]), screens[0] if screens else None)
    if screen:                                                          # stays on the Terminal window's screen
        sx, sy, sw, sh = screen
        w, h = min(w, sw), min(h, sh)
        x, y = min(max(x, sx), sx + sw - w), min(max(y, sy), sy + sh - h)
    return int(round(x)), int(round(y)), int(round(w)), int(round(h))


GEOM_JXA = r"""
ObjC.import('AppKit');
function run(argv) {
  var out = {screens: []}, ss = $.NSScreen.screens, H = ss.objectAtIndex(0).frame.size.height;
  out.full = [];
  for (var i = 0; i < ss.count; i++) {
    var f = ss.objectAtIndex(i).visibleFrame, g = ss.objectAtIndex(i).frame;
    out.screens.push([f.origin.x, H - (f.origin.y + f.size.height), f.size.width, f.size.height]);
    out.full.push([g.origin.x, H - (g.origin.y + g.size.height), g.size.width, g.size.height]);
  }
  var T = Application('Terminal');
  if (!T.running()) return JSON.stringify(out);
  var ws = T.windows(), pick = null;
  for (var j = 0; j < ws.length && !pick; j++) {
    try { var ts = ws[j].tabs(); for (var k = 0; k < ts.length; k++) if (ts[k].tty() === argv[0]) { pick = ws[j]; break; } } catch (e) {}
  }
  if (!pick && T.frontmost() && ws.length) pick = ws[0];
  if (pick) { var b = pick.bounds(); out.window = [b.x, b.y, b.width, b.height]; }
  return JSON.stringify(out);
}
"""

def geometry(pane, socket, mode):
    """(x, y, w, h) over the tab (or its Terminal window), or None: then the window opens where the browser puts it.
    None when the tab has no attached client, Terminal.app does not show it, or AppleScript is refused."""
    if mode not in ("tab", "window") or not pane:
        return None
    try:
        fake = json.loads(os.environ.get("MT_VIEW_GEOM") or "null")            # tests: replaces the question to macOS
        if fake is None and os.environ.get("MT_VIEW_NOOPEN"):
            return None
        r = agent.tmux("display", "-p", "-t", pane, "#{session_name}|#{pane_left}|#{pane_top}|#{pane_width}|#{pane_height}"
                       "|#{window_height}|#{status-position}", socket=socket or None)
        session, left, top, cols, rows, win_rows, status = r.stdout.strip().rsplit("|", 6)
        clients = []
        r = agent.tmux("list-clients", "-F", "#{client_activity}|#{client_width}|#{client_height}|#{client_tty}|#{client_session}", socket=socket or None)
        for line in r.stdout.splitlines():
            act, cw, ch, tty, sess = line.split("|", 4)
            if sess == session and tty.startswith("/dev/"):
                clients.append((int(act or 0), int(cw), int(ch), tty))
        if clients:
            _, all_cols, all_rows, tty = max(clients)
        elif fake and fake.get("client"):
            (all_cols, all_rows), tty = fake["client"], ""
        else:
            return None
        if fake is None:
            r = subprocess.run(["/usr/bin/osascript", "-l", "JavaScript", "-e", GEOM_JXA, tty], capture_output=True, text=True, timeout=4)
            fake = json.loads(r.stdout)
        if not fake.get("window"):
            return None
        top_rows = int(top) + (all_rows - int(win_rows) if status == "top" else 0)   # status line above the panes
        return place_rect(mode, fake["window"], (int(left), top_rows, int(cols), int(rows), all_cols, all_rows), fake.get("screens") or [],
                          full=fake.get("full") or [])
    except (ValueError, OSError, subprocess.SubprocessError, AttributeError, TypeError, KeyError):
        return None


CHROME_FLAGS = ["--no-first-run", "--no-default-browser-check", "--disable-sync", "--hide-crash-restore-bubble", "--disable-extensions",
                "--disable-component-update", "--disable-background-networking", "--disable-breakpad", "--use-mock-keychain",
                "--disk-cache-size=1", "--media-cache-size=1", "--disable-features=Translate,MediaRouter,OptimizationHints"]


def open_window(url, browser, rect=None, front=True):
    """One viewer window on the url. Chrome installed: a window without tabs, in the viewer's OWN Chrome (its own
    profile folder state/view/chrome): the owner's Chrome is never touched, and a full-screen window there cannot pull
    this one into full screen. rect = (x, y, w, h) over the tab. front: come to the front (only when the owner asked:
    a tab selected, a notification clicked); else behind everything, without taking the keyboard."""
    how = [] if front else ["-g"]
    chrome = chrome_app()
    plain = browser == "default"
    args = how + ["-n", "-a", chrome or "Google Chrome", "--args", "--user-data-dir=" + vpath("chrome")] + CHROME_FLAGS + [
        f"--app={url}", f"--window-size={rect[2]},{rect[3]}" if rect else "--window-size=1100,1000"] + (
        [f"--window-position={rect[0]},{rect[1]}"] if rect else [])
    if plain:
        args = how + [url]                       # a tab of the default browser: no hiding with the tmux tab there
    if os.environ.get("MT_VIEW_NOOPEN"):         # tests: what would be run is only written down
        with open(vpath("window.log"), "a") as f:
            f.write("open " + " ".join(args) + "\n")
        return
    subprocess.run(["/usr/bin/open"] + args, capture_output=True)


def front_app():
    if "MT_NOTIFY_FRONT" in os.environ:           # tests (same variable as notify.py)
        return os.environ["MT_NOTIFY_FRONT"]
    try:
        asn = subprocess.run(["/usr/bin/lsappinfo", "front"], capture_output=True, text=True, timeout=3).stdout.strip()
        out = subprocess.run(["/usr/bin/lsappinfo", "info", "-only", "name", asn], capture_output=True, text=True, timeout=3).stdout
        m = re.search(r'"LSDisplayName"="([^"]*)"', out)
        return m.group(1) if m else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def tab_view(pane, socket, front=False):
    """(selected, on_screen, looking) for a tab: selected pane of a board that a client shows; that board on screen;
    looking (asked with front=True): the owner looks at it now, Terminal being the app in front."""
    r = agent.tmux("display", "-p", "-t", pane, "#{pane_id}|#{pane_active}|#{window_active}|#{session_name}", socket=socket or None)
    if r.returncode or not r.stdout.startswith(pane + "|"):
        return False, False, False
    _, active, window, session = (r.stdout.strip().split("|", 3) + [""] * 4)[:4]
    clients = agent.tmux("list-clients", "-F", "#{client_session}", socket=socket or None).stdout.splitlines()
    on_screen = session in clients
    selected = on_screen and active == "1" and window == "1"
    return selected, on_screen, bool(front and selected and front_app() == "Terminal")


def view_url(info, fid):
    return f"http://127.0.0.1:{info['port']}/v/{fid}?t={urllib.parse.quote(info['token'])}"


def start_app():
    """The native viewer app, in the background (it has no Dock icon and never becomes the active app)."""
    if os.environ.get("MT_VIEW_NOOPEN"):
        with open(vpath("window.log"), "a") as f:
            f.write("viewer --state " + view_dir() + "\n")
        return
    subprocess.run(["/usr/bin/open", "-g", "-n", "-a", viewer_app() or "", "--args", "--state", view_dir()], capture_output=True)


def show(info, fid, entry, browser, place):
    rect = geometry(entry.get("pane") or "", entry.get("socket") or "", place)
    if browser == "native":                 # a panel of the viewer app, at that rectangle; the app is started if it is not there
        code, body = call(info, f"/api/shell/{fid}", post={"show": True, "frame": list(rect) if rect else None})
        try:
            there = json.loads(body).get("app") if code == 200 else False
        except ValueError:
            there = False
        if not there:
            start_app()
        return
    call(info, f"/api/launch/{fid}", post={})
    open_window(view_url(info, fid), browser, rect)


def cmd_sync(_):
    """Run by the tmux hooks on every change of tab or board: cheap when no viewer exists (no server, or no window)."""
    if not os.path.exists(vpath("server.json")):
        return 0
    info = running()
    if not info:
        return 0
    code, body = call(info, "/api/windows")
    try:
        wins = json.loads(body) if code == 200 else {}
    except ValueError:
        wins = {}
    if not wins:
        return 0
    _, browser, place, mode = settings()
    if browser == "default":
        return 0                                   # windows of the default browser cannot be hidden and brought back
    files = read_json(vpath("files.json"), {})
    if any(w.get("via") == "native" and w.get("state") == "shown" for w in wins.values()):
        try:                                       # the app was quit or crashed: started again, it shows its panels again
            if not json.loads(call(info, "/api/shellinfo")[1]).get("app"):
                start_app()
        except ValueError:
            pass
    for fid, w in wins.items():
        e = files.get(fid)
        if not isinstance(e, dict) or not e.get("pane"):
            continue
        selected, on_screen, _ = tab_view(e["pane"], e.get("socket") or "")
        native = w.get("via") == "native"
        live = w.get("state") == "shown" if native else (w.get("live", 0) > 0 or time.time() - w.get("launch", 0) < 20)   # being opened counts
        what = decide(mode, w.get("state"), live, selected, on_screen)
        if what == "show":
            show(info, fid, e, browser, place)
        elif what == "park":
            call(info, f"/api/shell/{fid}" if native else f"/api/park/{fid}", post={"show": False} if native else {})
    return 0


def cmd_show(argv):
    """view.py show [pane] : the owner asks for the viewer of a tab now (Ctrl-b V): its most recent file, in front."""
    pane = argv[0] if argv else os.environ.get("TMUX_PANE", "")
    info = running()
    mine = [(e.get("added", 0), fid, e) for fid, e in read_json(vpath("files.json"), {}).items()
            if isinstance(e, dict) and e.get("pane") == pane and pane]
    if not info or not mine:
        agent.tmux("display-message", "-t", pane, "No file to view for this tab") if re.fullmatch(r"%\d+", pane or "") else None
        return 1
    try:
        wins = json.loads(call(info, "/api/windows")[1] or "{}")
    except ValueError:
        wins = {}
    _, fid, e = max(mine, key=lambda m: (wins.get(m[1], {}).get("state") in ("pending", "parked"), m[0]))   # one that waits, else the latest
    w = wins.get(fid, {})
    if (w.get("state") == "shown" if w.get("via") == "native" else w.get("live", 0) > 0) or time.time() - w.get("launch", 0) < 20:
        return 0
    _, browser, place, _ = settings()
    show(info, fid, e, browser, place)
    return 0


def announce(pane, path, due, looking):
    """Mac notification "<file> is ready to view" (notify.py): its click goes to the tab and shows the window."""
    if not due or (os.environ.get("MT_VIEW_NOOPEN") and not os.environ.get("MT_NOTIFY_LOG")):   # tests never notify for real
        return
    env = dict(os.environ, MT_STATE=agent.state_dir())
    if looking:                                        # the owner is on that tab: say it there too
        env["MT_NOTIFY_FORCE"] = "1"
        agent.tmux("display-message", "-t", pane, "-d", "6000", f"{os.path.basename(path)} is ready to view: Ctrl-b V, or click the notification")
    subprocess.Popen(["/usr/bin/python3", "-I", os.path.join(HERE, "notify.py"), pane, "view", os.path.basename(path)], env=env,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


def cmd_open(argv):
    opt, words = {"pane": os.environ.get("TMUX_PANE", ""), "title": ""}, []
    while argv:
        a = argv.pop(0)
        if a in ("--pane", "--title") and argv:
            opt[a[2:]] = argv.pop(0)
        elif a == "--":
            words += argv
            break
        else:
            words.append(a)
    if len(words) != 1:
        sys.exit("usage: view.py open <file> [--pane %N] [--title T]")
    enabled, browser, place, show_mode = settings()
    if not enabled:
        sys.exit("view: the file viewer is switched off (settings.sh set view.enabled true)")
    path = os.path.realpath(os.path.expanduser(words[0]))
    try:
        mode = os.stat(path).st_mode
    except OSError:
        sys.exit(f"view: no such file: {words[0]}")
    if not stat.S_ISREG(mode):
        sys.exit(f"view: not a regular file: {words[0]}")
    if not os.access(path, os.R_OK):
        sys.exit(f"view: cannot read: {words[0]}")
    pane, socket = opt["pane"], ""
    if pane:
        r = agent.tmux("display", "-p", "-t", pane, "#{pane_id}|#{socket_path}") if re.fullmatch(r"%\d+", pane) else None
        if r and r.returncode == 0 and r.stdout.startswith(pane + "|"):
            socket = r.stdout.strip().split("|", 1)[1]
        else:
            print(f"view: tab {pane} not found: feedback from the viewer will not reach a tab", file=sys.stderr)
            pane = ""
    os.makedirs(view_dir(), mode=0o700, exist_ok=True)
    with open(vpath("lock"), "w") as lock:              # one server, one writer of the registry at a time
        fcntl.flock(lock, fcntl.LOCK_EX)
        info = ensure_server()
        files = read_json(vpath("files.json"), {})
        if not isinstance(files, dict):
            files = {}
        now = int(time.time())
        files = {k: v for k, v in files.items() if isinstance(v, dict) and v.get("added", 0) > now - 7 * 86400}
        fid = next((k for k, v in files.items() if v.get("path") == path and v.get("pane") == pane and v.get("socket") == socket), None)
        if not fid:
            fid = secrets.token_hex(8)
            files[fid] = {"key": secrets.token_urlsafe(18)}
        files[fid].update(path=path, pane=pane, socket=socket, title=clean(opt["title"])[:120], cwd=os.getcwd(), added=now)
        write_json(vpath("files.json"), files)
    url = view_url(info, fid)
    code, body = call(info, f"/api/pending/{fid}", post={})
    try:
        got = json.loads(body) if code == 200 else {}
    except ValueError:
        got = {}
    entry = {"pane": pane, "socket": socket}
    if got.get("live"):
        print("view: already open in a viewer window (it reloads by itself when the file changes)", file=sys.stderr)
    elif not pane or show_mode == "always":                 # no tab to follow: the window opens now, in front
        show(info, fid, entry, browser, place)
    elif browser == "default":
        call(info, f"/api/launch/{fid}", post={})      # default browser: a background tab, at once; nothing follows the tab
        open_window(url, browser, front=False)
        announce(pane, path, got.get("notify"), False)
    else:
        # The window waits for the owner: it shows when they select that tab or click the notification (view.py sync).
        looking = tab_view(pane, socket, front=True)[2]
        if looking and browser == "native":            # on that tab already: the panel floats over it, the keyboard stays
            show(info, fid, entry, browser, place)
        else:                                          # (a Chrome window would take the keyboard: it waits for a click)
            announce(pane, path, got.get("notify"), looking)
    print(url)
    return 0


def cmd_last(argv):
    pane = argv[0] if argv else os.environ.get("TMUX_PANE", "")
    if not re.fullmatch(r"%\d+", pane or ""):
        sys.exit("usage: view.py last [%pane]")
    best = None
    try:
        with open(os.path.join(agent.state_dir(), pane.lstrip("%") + ".produced")) as f:
            for line in f.read().splitlines():
                try:
                    st = os.stat(line)
                except OSError:
                    continue
                if line and stat.S_ISREG(st.st_mode) and (not best or st.st_mtime >= best[0]):
                    best = (st.st_mtime, line)
    except OSError:
        pass
    if not best:
        sys.exit(f"view: no file recorded for {pane} in its last turn")
    return cmd_open([best[1], "--pane", pane])


def cmd_list(_):
    info = running()
    for fid, e in read_json(vpath("files.json"), {}).items():
        url = view_url(info, fid) if info else "(server not running)"
        print(f"{fid}  {e.get('pane') or '-':5}  {short(e.get('path', ''))}  {url}")
    return 0


def cmd_stop(_):
    info = running()
    if not info:
        print("view: no server running")
        return 0
    call(info, "/api/stop", post={})
    for _ in range(60):
        if not running():
            break
        time.sleep(0.05)
    print("view: server stopped")
    return 0


def main():
    cmds = {"open": cmd_open, "last": cmd_last, "list": cmd_list, "stop": cmd_stop, "sync": cmd_sync, "show": cmd_show, "_serve": cmd_serve}
    if len(sys.argv) < 2 or sys.argv[1] not in cmds:
        print(__doc__)
        sys.exit(2)
    sys.exit(cmds[sys.argv[1]](sys.argv[2:]) or 0)


if __name__ == "__main__":
    main()
