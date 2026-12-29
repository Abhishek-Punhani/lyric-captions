"""Pretend lrclib.net (port 8081) and Ollama (port 8082). Nothing leaves the computer during the test."""
import http.server, json, sys, threading, time

RECORD = lambda i, text: {"id": i, "trackName": "Real <b>& co", "artistName": "Net Band", "duration": 60, "syncedLyrics": text}
URDU, HINDI = "[00:01.00]آج صبح", "[00:01.00]आज सुबह बाज़ार <b>गया & आया"

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def answer(self, value, code=200):
        data = json.dumps(value).encode()
        self.send_response(code); self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
    def do_GET(self):
        exact = self.path.startswith("/api/get")
        if self.path == "/api/tags": self.answer({"models": [{"name": "stub"}]})
        elif "Real" in self.path: self.answer(RECORD(1, URDU) if exact else [RECORD(1, URDU), RECORD(2, HINDI)])
        else: self.answer({} if exact else [], 404 if exact else 200)
    def do_POST(self):
        prompt = json.loads(self.rfile.read(int(self.headers["Content-Length"])))["prompt"]
        self.answer({"response": "(translated) line of %d letters" % len(prompt.split("\n\n")[-1])})

for port in (8081, 8082): threading.Thread(target=http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever, daemon=True).start()
time.sleep(float(sys.argv[1]) if len(sys.argv) > 1 else 100)
