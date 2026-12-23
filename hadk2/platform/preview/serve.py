#!/usr/bin/env python3
"""Expose a private Weston preview to the browser on the same phone."""

import hmac
import http.server
import json
import os
from pathlib import Path
import re
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time


WIDTH, HEIGHT = 540, 1080
PAGE = """<!doctype html>
<html lang="zh"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer">
<title>Sailfish Settings</title>
<style>
html,body{margin:0;width:100%;height:100%;background:#000;overflow:hidden}
body{display:grid;place-items:center}
img{width:min(100vw,50vh);height:auto;display:block;touch-action:none;user-select:none}
button{position:fixed;bottom:0.5rem;left:0.5rem;padding:0.45rem 0.75rem;color:white;background:#171717;border:1px solid #eee;border-radius:0.5rem}
</style>
<img id="screen" alt="Sailfish Settings" draggable="false">
<button id="back" type="button">返回</button>
<script>
const screen = document.getElementById('screen');
let pending = Promise.resolve();
let pointer = null, lastMove = 0, frame = 0;
function refresh() { screen.src = 'frame?' + (++frame); }
screen.onload = screen.onerror = () => setTimeout(refresh, 500);
function send(event, action) {
  const rect = screen.getBoundingClientRect();
  if (!rect.width || !rect.height) return;
  const x = Math.max(0, Math.min(539, Math.floor(540*(event.clientX-rect.left)/rect.width)));
  const y = Math.max(0, Math.min(1079, Math.floor(1080*(event.clientY-rect.top)/rect.height)));
  pending = pending.catch(() => {}).then(() => fetch('touch', {
    method:'POST', headers:{'Content-Type':'application/json'},
    body:JSON.stringify([action,x,y])
  }));
}
screen.onpointerdown = event => {
  if (pointer !== null) return;
  pointer = event.pointerId;
  screen.setPointerCapture(pointer);
  send(event, 1);
};
screen.onpointermove = event => {
  if (event.pointerId === pointer && performance.now()-lastMove >= 48) {
    lastMove = performance.now();
    send(event, 2);
  }
};
screen.onpointerup = screen.onpointercancel = event => {
  if (event.pointerId === pointer) {
    send(event, 0);
    pointer = null;
  }
};
document.getElementById('back').onclick = () => {
  if (pointer === null) pending = pending.catch(() => {}).then(() => fetch('back', {method:'POST'}));
};
refresh();
</script>
</html>
""".encode("utf-8")


class Preview:
    def __init__(self, port, token, mode):
        self.host = f"127.0.0.1:{port}"
        self.token = "/" + token + "/"
        self.page = PAGE
        if mode == "lipstick":
            self.page = self.page.replace(b"Sailfish Settings", b"Sailfish OS").replace(
                b"min(100vw,50vh)", b"min(calc(100vw - 64px),50vh)"
            )
        self.directory = Path(os.environ["XDG_RUNTIME_DIR"])
        self.input_socket = self.directory / "marble-preview-input.sock"
        self.lock = threading.Lock()
        self.input_lock = threading.Lock()
        self.frame = b""
        self.frame_time = 0.0

    def screen(self):
        with self.lock:
            if not self.frame or time.monotonic() - self.frame_time >= 0.45:
                with tempfile.TemporaryDirectory(dir=self.directory) as scratch:
                    subprocess.run(
                        ["/marble-weston/bin/weston-screenshooter"],
                        cwd=scratch, check=True, timeout=4,
                        env={**os.environ, "LD_LIBRARY_PATH": "/marble-weston/lib:/marble-gfx/lib"},
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                    )
                    png = next(Path(scratch).glob("wayland-screenshot-*.png")).read_bytes()
                    if png[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack_from(">II", png, 16) != (WIDTH, HEIGHT):
                        raise ValueError("Invalid preview frame")
                self.frame = png
                self.frame_time = time.monotonic()
            return self.frame

    def touch(self, values):
        if not isinstance(values, list) or len(values) != 3 or any(type(item) is not int for item in values):
            raise ValueError("Invalid input")
        action, x, y = values
        if action not in (0, 1, 2) or not (0 <= x < WIDTH and 0 <= y < HEIGHT):
            raise ValueError("Input outside the preview")
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as client:
            client.settimeout(1)
            client.sendto(f"{action} {x} {y}".encode(), str(self.input_socket))

    def back(self):
        self.touch([1, 6, 580])
        for x in (20, 45, 80, 115, 165, 220, 280, 340, 420):
            self.touch([2, x, 580])
            time.sleep(0.045)
        self.touch([0, 485, 580])


def handler_for(preview):
    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *_args):
            pass

        def matches(self, suffix=""):
            return self.headers.get("Host") == preview.host and hmac.compare_digest(
                self.path.split("?", 1)[0], preview.token + suffix
            )

        def send(self, body, content_type):
            self.send_response(200)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if self.matches():
                self.send(preview.page, "text/html; charset=utf-8")
            elif self.matches("frame"):
                try:
                    self.send(preview.screen(), "image/png")
                except (OSError, ValueError, StopIteration, subprocess.SubprocessError):
                    self.send_error(503)
            else:
                self.send_error(404)

        def do_POST(self):
            if not (self.matches("touch") or self.matches("back")) or self.headers.get("Origin") != "http://" + preview.host:
                self.send_error(404)
                return
            try:
                with preview.input_lock:
                    length = int(self.headers.get("Content-Length", "0"))
                    if self.matches("back") and length == 0:
                        preview.back()
                    elif self.matches("touch") and 0 < length <= 128:
                        preview.touch(json.loads(self.rfile.read(length)))
                    else:
                        raise ValueError("Invalid request size")
            except (TypeError, ValueError):
                self.send_error(400)
                return
            except OSError:
                self.send_error(503)
                return
            self.send_response(204)
            self.end_headers()

    return Handler


if __name__ == "__main__":
    port = int(sys.argv[1])
    token = sys.argv[2]
    mode = sys.argv[3] if len(sys.argv) > 3 else "settings"
    if mode not in {"settings", "lipstick"}:
        raise SystemExit("Invalid preview mode")
    if not 1024 <= port < 65536 or not re.fullmatch(r"[0-9a-f]{32}", token):
        raise SystemExit("Invalid preview address")
    preview = Preview(port, token, mode)
    with http.server.ThreadingHTTPServer(("127.0.0.1", port), handler_for(preview)) as server:
        server.serve_forever()
