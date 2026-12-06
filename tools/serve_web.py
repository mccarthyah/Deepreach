#!/usr/bin/env python3
"""Static preview server for the Deepreach web build.

Binds 0.0.0.0 so Arena's preview proxy can reach it, emits COOP/COEP headers
and correct WASM/PCK MIME types, and disables caching for iterative previews.
"""
from __future__ import annotations

import http.server
import os
import sys

PORT = int(os.environ.get("PORT", "8060"))
DIRECTORY = sys.argv[1] if len(sys.argv) > 1 else "build/web"


class PreviewHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=DIRECTORY, **kwargs)

    def end_headers(self) -> None:
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cross-Origin-Resource-Policy", "cross-origin")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def guess_type(self, path: str) -> str:
        if path.endswith(".wasm"):
            return "application/wasm"
        if path.endswith(".pck"):
            return "application/octet-stream"
        if path.endswith(".js"):
            return "text/javascript"
        return super().guess_type(path)

    def log_message(self, fmt: str, *args) -> None:
        sys.stderr.write("[preview] %s\n" % (fmt % args))


if __name__ == "__main__":
    server = http.server.ThreadingHTTPServer(("0.0.0.0", PORT), PreviewHandler)
    print(f"Serving {os.path.abspath(DIRECTORY)} on http://0.0.0.0:{PORT}", flush=True)
    server.serve_forever()
