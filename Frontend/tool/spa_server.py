from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


WEB_ROOT = Path(__file__).resolve().parents[1] / "build" / "web"


class FlutterSpaHandler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(WEB_ROOT), **kwargs)

    def send_error(self, code, message=None, explain=None):
        if code == 404 and "text/html" in self.headers.get("Accept", ""):
            self.path = "/index.html"
            self.command = "GET"
            self.do_GET()
            return
        super().send_error(code, message, explain)


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 5173), FlutterSpaHandler).serve_forever()
