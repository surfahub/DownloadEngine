"""Verify the real URLSession adapter against an ephemeral local fixture."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import subprocess
import threading

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        if self.path == "/stream-large":
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            try:
                self.wfile.write(b"X" * 32)
            except (BrokenPipeError, ConnectionResetError):
                pass
            return
        routes = {
            "/ok": (200, "text/plain", b"synthetic"),
            "/missing": (404, "text/plain", b"missing"),
            "/mime": (200, "application/json", b"{}"),
            "/declared-large": (200, "text/plain", b"X" * 32),
            "/redirect": (302, "text/plain", b""),
            "/exact": (200, "text/plain", b"A" * 16),
        }
        status, mime, data = routes.get(self.path, (404, "text/plain", b""))
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(data)))
        if status == 302:
            self.send_header("Location", "/ok")
        self.end_headers()
        try:
            self.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError):
            pass

def main():
    project = Path(__file__).resolve().parent.parent
    executable = project / ".build" / "debug" / "DownloadDemo"
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        worker = threading.Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            subprocess.run([str(executable), "--loopback-test", str(server.server_address[1])],
                           check=True, timeout=30)
        finally:
            server.shutdown()
            worker.join()

if __name__ == "__main__":
    main()
