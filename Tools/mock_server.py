#!/usr/bin/env python3
"""Local error-path mock for manual testing (not used by the unit tests). Usage: mock_server.py [port]  (default 28210)
Login/me/health succeed; every data endpoint misbehaves by path:
  dashboard -> 503 + Retry-After: 2     radar -> 429 + Retry-After: 30     news -> 429
  growth -> truncated JSON               benchmarks -> 35 s slow reply     sync/status -> 401
  everything else -> 503 without Retry-After"""
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

class H(BaseHTTPRequestHandler):
    def _send(self, code, body=b"{}", headers=None):
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        for k, v in (headers or {}).items(): self.send_header(k, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers(); self.wfile.write(body)

    def _route(self):
        p = self.path.split("?")[0]
        if p == "/api/health": return self._send(200, b'{"status":"ok","app":"rushify","version":"0.4.2"}')
        if p == "/api/auth/login": return self._send(200, b'{"access_token":"mock-token","token_type":"bearer"}')
        if p == "/api/auth/me": return self._send(200, b'{"id":1,"email":"m@x","username":"mock","role":"user","base_currency":"GBP"}')
        if p.endswith("/dashboard"): return self._send(503, b'{"detail":"Server busy"}', {"Retry-After": "2"})
        if p.endswith("/radar"): return self._send(429, b'{"detail":"Too many requests"}', {"Retry-After": "30"})
        if p.endswith("/news"): return self._send(429, b'{"detail":"News refresh limited to once per minute"}', {"Retry-After": "60"})
        if p.endswith("/growth"):
            body = b'{"periods":[{"label":"2026-01","price'
            self.send_response(200); self.send_header("Content-Length", str(len(body) + 50)); self.end_headers()
            self.wfile.write(body); self.wfile.flush(); self.close_connection = True; return
        if p.endswith("/benchmarks"): time.sleep(35); return self._send(200, b'{"series":[]}')
        if p.endswith("/sync/status"): return self._send(401, b'{"detail":"Not authenticated"}')
        return self._send(503, b'{"detail":"down"}')

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = _route
    def log_message(self, *a): sys.stderr.write("%s %s\n" % (self.command, self.path))

if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1]) if len(sys.argv) > 1 else 28210), H).serve_forever()
