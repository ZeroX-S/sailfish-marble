#!/usr/bin/env python3
"""Offer one verified Sailfish archive to the USB-connected Redmi."""

import argparse
import errno
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
import shutil
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_id")
    parser.add_argument("archive", type=Path)
    parser.add_argument("--keep-native-file", type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"[a-f0-9]{16}", args.run_id) or not args.archive.is_file():
        parser.error("expected a run ID and a rootfs archive")

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.client_address[0] != "192.168.231.1":
                self.send_error(404)
                return
            if self.path == f"/{args.run_id}/keep" and args.keep_native_file:
                try:
                    receipt = args.keep_native_file.read_bytes()
                except FileNotFoundError:
                    self.send_error(404)
                    return
                if not re.fullmatch(
                    args.run_id.encode() + rb"\|[0-9a-f-]{36}\n", receipt
                ):
                    self.send_error(404)
                    return
                self.send_response(200)
                self.send_header("Content-Length", str(len(receipt)))
                self.end_headers()
                self.wfile.write(receipt)
                return
            if self.path != f"/{args.run_id}/rootfs.tar.gz":
                self.send_error(404)
                return
            with args.archive.open("rb") as archive:
                self.send_response(200)
                self.send_header("Content-Type", "application/gzip")
                self.send_header("Content-Length", str(args.archive.stat().st_size))
                self.end_headers()
                shutil.copyfileobj(archive, self.wfile, length=256 * 1024)
            print(f"marble_netboot_transfer=complete|id={args.run_id}", flush=True)

    deadline = time.monotonic() + 180
    while True:
        try:
            server = ThreadingHTTPServer(("192.168.231.2", 18081), Handler)
        except OSError as error:
            if error.errno != errno.EADDRNOTAVAIL or time.monotonic() >= deadline:
                raise
            time.sleep(0.4)
        else:
            break
    with server:
        server.serve_forever()


if __name__ == "__main__":
    main()
