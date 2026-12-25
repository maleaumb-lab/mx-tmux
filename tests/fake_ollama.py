#!/usr/bin/python3 -I
"""A stand-in for `ollama serve` (its API as in docs.ollama.com/api), on the address in OLLAMA_HOST. Its folder ($OLLAMA_MODELS, the one
setting the chat hands on) holds: have (one model per line), requests (one JSON line per question), starts (one JSON line per server: what
it was given), stops, cancelled (a question whose reader went away); cloud_on (exists = its cloud is not switched off)."""
import json
import os
import signal
import socket
import socketserver
import sys
import time

DIR = os.environ["OLLAMA_MODELS"]
SIZE = 3_300_000_000


def log(name, what):
    with open(os.path.join(DIR, name), "a") as f:
        f.write((what if isinstance(what, str) else json.dumps(what)) + "\n")


def have():
    try:
        with open(os.path.join(DIR, "have")) as f:
            return f.read().split()
    except OSError:
        return []


def outside():
    """Can this program reach another computer? 192.0.2.1 belongs to nobody: "no" is macOS refusing, "tried" an attempt that went out."""
    with socket.socket() as s:
        s.settimeout(0.3)
        try:
            s.connect(("192.0.2.1", 443))
        except PermissionError:
            return "no"
        except OSError:
            pass
        return "tried"


class Ollama(socketserver.StreamRequestHandler):
    def send(self, *events, status="200 OK"):
        self.wfile.write(f"HTTP/1.1 {status}\r\nContent-Type: application/x-ndjson\r\nConnection: close\r\n\r\n".encode())
        for ev in events:
            self.event(ev)

    def event(self, ev):
        self.wfile.write((json.dumps(ev) + "\n").encode())
        self.wfile.flush()

    def handle(self):
        method, path, _ = self.rfile.readline().decode().split()
        size = 0
        for line in iter(self.rfile.readline, b"\r\n"):
            if line.lower().startswith(b"content-length:"):
                size = int(line.split(b":")[1])
        body = json.loads(self.rfile.read(size) or b"{}")
        if path == "/api/version":
            self.send({"version": "0.40.26"})
        elif path == "/api/status":
            off = bool(os.environ.get("OLLAMA_NO_CLOUD")) and not os.path.exists(os.path.join(DIR, "cloud_on"))
            self.send({"cloud": {"disabled": off, "source": "env"}})
        elif path == "/api/tags":
            self.send({"models": [dict({"name": n, "model": n, "size": SIZE, "capabilities": ["embedding"] if "embed" in n else ["completion", "thinking"]},
                                       **({"remote_host": "https://ollama.com", "remote_model": "x"} if "far" in n else {})) for n in have()]})
        elif path == "/api/pull":
            if os.path.exists(os.path.join(DIR, "blobs", "sha256-abc-partial-0")):      # empty: Ollama cannot read how far it was
                return self.send({"status": "pulling manifest"}, {"error": "EOF"})
            self.send({"status": "pulling manifest"})
            for part in (1, 2, 3):
                self.event({"status": "pulling abc", "digest": "sha256:abc", "total": SIZE, "completed": SIZE * part // 3})
                time.sleep(0.3)
            log("have", body["model"])
            self.event({"status": "success"})
        elif path == "/api/chat":
            self.chat(body)

    def chat(self, body):
        log("requests", body)
        q = body["messages"][-1]["content"]
        if "crowded" in q:
            return self.send({"error": "model requires more system memory (6.1 GiB) than is available (2.0 GiB)"}, status="500 Internal Server Error")
        bit = lambda content="", **more: {"model": body["model"], "message": dict({"role": "assistant", "content": content}, **more), "done": False}  # noqa: E731
        self.send()
        if body.get("think"):
            self.event(bit(thinking="SECRET REASONING "))
            self.event(bit(thinking="more of it"))
        try:
            for _ in range(20 if "slow" in q else 0):
                time.sleep(0.1)
                self.event(bit())
        except OSError:
            return log("cancelled", "1")
        if "die" in q:
            return
        if "elsewhere" in q:
            return self.event(dict(bit("hi"), remote_host="https://ollama.com"))
        self.event(bit(f"LLAMA({q[:40]}) "))
        self.event(bit("\x1b]0;owned\x07says hi."))
        self.event({"model": body["model"], "message": {"role": "assistant", "content": ""}, "done": True,
                    "done_reason": "length" if "endless" in q else "stop", "prompt_eval_count": 10, "eval_count": 5})


class Server(socketserver.ThreadingMixIn, socketserver.TCPServer):
    allow_reuse_address = daemon_threads = True

    def handle_error(self, *_):      # a reader that went away
        pass


def stopped(n, _):
    log("stops", str(n))
    os._exit(0)


if sys.argv[1:] != ["serve"]:
    sys.exit("only `serve`")
signal.signal(signal.SIGTERM, stopped)
host, port = os.environ["OLLAMA_HOST"].split(":")
log("starts", {"env": dict(os.environ), "outside": outside(), "pid": os.getpid()})
Server((host, int(port)), Ollama).serve_forever()
