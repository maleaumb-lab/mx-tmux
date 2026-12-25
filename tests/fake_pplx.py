#!/usr/bin/python3 -I
"""A stand-in for api.perplexity.ai: fake_pplx.py <folder>. Writes its port to <folder>/port, every request to <folder>/requests."""
import http.server
import json
import os
import sys
import time

DIR = sys.argv[1]


class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        with open(os.path.join(DIR, "requests"), "a") as f:
            f.write(json.dumps({"auth": self.headers.get("Authorization"), "path": self.path, **body}) + "\n")
        if self.headers.get("Authorization") != "Bearer pplx-good-key-0123456789":
            data = json.dumps({"error": {"message": "Invalid API key provided.", "type": "invalid_api_key", "code": 401}}).encode()
            self.send_response(401)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        q = body["input"]
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()

        def ev(kind, **data):
            self.wfile.write(f"event: {kind}\ndata: {json.dumps({'type': kind, **data})}\n\n".encode())
            self.wfile.flush()
        ev("response.created", response={"id": "resp_x", "status": "in_progress"})
        if "slow" in q:
            time.sleep(2)
        if "breaks" in q:
            ev("response.failed", response={"id": "resp_x", "status": "failed", "error": {"message": "the model gave up"}})
            return
        if "cut" in q:
            ev("response.output_text.delta", delta="half an ans")
            return
        found = {"type": "search_results", "queries": ["paris weather"], "results": [
            {"id": 1, "title": "Unused page", "url": "https://example.org/unused"},
            {"id": 2, "title": "Used \x1b[31mpage", "url": "https://example.org/used"}]}
        ev("response.output_item.done", item=found)
        text = f"ECHO({q}) \x1b]0;owned\x07is sunny.[web:2]"
        for i in range(0, len(text), 7):
            ev("response.output_text.delta", delta=text[i:i + 7])
        ev("response.completed", response={"id": "resp_%d" % len(open(os.path.join(DIR, "requests")).readlines()), "status": "completed",
           "output": [found, {"type": "message", "content": [{"type": "output_text", "text": text}]}],
           "usage": {"cost": {"total_cost": 0.0123, "currency": "USD"}}})


srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
with open(os.path.join(DIR, "port.tmp"), "w") as f:
    f.write(str(srv.server_port))
os.replace(os.path.join(DIR, "port.tmp"), os.path.join(DIR, "port"))
srv.serve_forever()
