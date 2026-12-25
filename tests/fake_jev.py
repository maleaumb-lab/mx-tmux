#!/usr/bin/python3 -I
"""A stand-in for TypeSafe's API (https://docs.typesafe.ai/api/system-one) on this Mac: fake_jev.py <folder>. Writes its port to
<folder>/port and every request to <folder>/requests. The key that works is good-key-0123456789."""
import http.server
import json
import os
import sys
import time

DIR = sys.argv[1]


class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def send(self, code, body, **head):
        data = json.dumps(body).encode()
        self.send_response(code)
        for k, v in head.items():
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def seen(self, body=None):
        with open(os.path.join(DIR, "requests"), "a") as f:
            f.write(json.dumps({"path": self.path, "key": self.headers.get("Authorization"), "body": body}) + "\n")
        return self.headers.get("Authorization") == "Bearer good-key-0123456789"

    def do_GET(self):
        self.send(200, {"data": [{"id": "jev-latest"}, {"id": "jev-1.16.0"}]}) if self.seen() else self.send(401, {"detail": "bad key"})

    def do_POST(self):
        b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if not self.seen(b):
            return self.send(401, {"detail": "bad key"})
        if "slow" in b["state"]:
            time.sleep(2)
        if "elsewhere" in b["state"]:
            return self.send(302, {}, Location="http://127.0.0.1:9/steal")
        if "busy" in b["state"]:
            return self.send(429, {"detail": "slow down"})
        if "invalid" in b["state"]:
            return self.send(422, {"detail": [{"loc": ["body"], "msg": "field \x1b]0;owned\x07required", "type": "missing"}]})
        out = {}
        for name, q in b["questions"].items():
            if q["type"] == "noul":
                out[name] = {"type": "noul", "noul": 0.02 if "calm" in b["state"] else 0.98}
            elif q["type"] == "choice":
                names = list(q["criteria"])
                out[name] = {"type": "choice", "choice": names[0], "confidence": 0.7, "probabilities": {n: 0.8 if n == names[0] else 0.1 for n in names}}
            else:
                n = len(q["criteria"])
                out[name] = {"type": "score", "score": n - 1.2, "confidence": 0.38, "legend": {str(i): c for i, c in enumerate(q["criteria"])},
                             "probabilities": {str(i): 1 / n for i in range(n)}}
        self.send(200, {"model": "jev-1.14.0", "answers": out, "usage": {"input_tokens": 120, "output_tokens": 12}})


s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
with open(os.path.join(DIR, "port.new"), "w") as f:
    f.write(str(s.server_address[1]))
os.rename(os.path.join(DIR, "port.new"), os.path.join(DIR, "port"))
s.serve_forever()
