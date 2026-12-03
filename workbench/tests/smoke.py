"""Exercise the local workbench build without contacting its gateway or reading credentials."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import subprocess
import sys
import threading
from urllib.parse import urlsplit, parse_qs

bundle = Path(sys.argv[1]) if len(sys.argv) > 1 else Path.home() / "Applications/Claude 连接 工作台.app"
data = (bundle / "Contents/MacOS/ClaudeConnect").read_bytes()
style = data.index(b":root{")
html = data.index(b"<!doctype html>", style)
script = data.index(b"'use strict';\r\nconst $=")
assets = {
    "/": ("text/html", data[html:data.index(b"</html>", html) + 7]),
    "/style.css": ("text/css", data[style:html]),
    "/app.js": ("text/javascript", data[script:data.index(b"status();\r\n", script) + 9]),
}


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        route = urlsplit(self.path)
        if route.path in assets:
            content_type, body = assets[route.path]
        else:
            if route.path == "/api/status":
                result = dict(message="测试已连接", phase="ready", wanted=True, port=10808)
            elif route.path == "/api/summary":
                result = dict(data=dict(totals=dict(requests=42), accounts=[dict(name="Demo", account_tier="max")]))
            elif route.path == "/api/options":
                result = dict(data=dict(keys=[], models=[]))
            elif route.path == "/api/logs":
                query = parse_qs(route.query)
                if query.get("exclude_status_200") != ["1"]:
                    self.send_error(400)
                    return
                next_page = "cursor_id" in query
                row = dict(sessionId="fixture-next" if next_page else "fixture-first", statusCode=503)
                result = dict(data=dict(logs=[row], hasMore=not next_page, nextCursor=dict(id="2", createdAt="2025-01-01")))
            else:
                self.send_error(404)
                return
            result["queried_at"] = "2025-01-01T00:00:00Z"
            content_type, body = "application/json", json.dumps(result).encode()
        self.send_response(200)
        self.send_header("Content-Type", content_type + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    subprocess.run(["xcrun", "swift", Path(__file__).with_name("ui.swift"),
                    f"http://127.0.0.1:{server.server_port}/"], check=True, timeout=90)
