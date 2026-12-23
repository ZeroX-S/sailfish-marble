#!/usr/bin/env python3
"""Offer one verified Sailfish archive to the USB-connected Redmi."""

import argparse
from contextlib import contextmanager
import errno
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
import subprocess
import time


@contextmanager
def open_archive(path, lima):
    if not lima:
        with path.open("rb") as archive:
            yield archive
        return

    with subprocess.Popen([*lima, "cat", "--", str(path)], stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE) as producer:
        try:
            yield producer.stdout
            if producer.wait(timeout=5) != 0:
                raise OSError("Lima archive reader failed")
        finally:
            if producer.poll() is None:
                producer.kill()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_id")
    parser.add_argument("archive", type=Path)
    parser.add_argument("--keep-native-file", type=Path)
    parser.add_argument("--lima-instance", help="read the image from this running Lima instance")
    args = parser.parse_args()
    if not re.fullmatch(r"[a-f0-9]{16}", args.run_id):
        parser.error("expected a hexadecimal run ID")
    lima = None
    if args.lima_instance:
        if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]*", args.lima_instance) or not args.archive.is_absolute():
            parser.error("a Lima source requires an instance name and an absolute image path")
        lima = ["limactl", "shell", args.lima_instance, "--", "sudo", "-n"]
        try:
            archive_bytes = int(subprocess.check_output(
                [*lima, "stat", "--dereference", "--format=%s", "--", str(args.archive)], timeout=10
            ))
            subprocess.run([*lima, "test", "-f", str(args.archive)], check=True, timeout=10)
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            parser.error(f"cannot read Lima image: {error}")
    else:
        if not args.archive.is_file():
            parser.error("expected a rootfs archive")
        archive_bytes = args.archive.stat().st_size
    content_type = "application/octet-stream" if lima else "application/gzip"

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
            try:
                with open_archive(args.archive, lima) as archive:
                    self.send_response(200)
                    self.send_header("Content-Type", content_type)
                    self.send_header("Content-Length", str(archive_bytes))
                    self.end_headers()
                    remaining = archive_bytes
                    while remaining:
                        chunk = archive.read(min(remaining, 256 * 1024))
                        if not chunk:
                            raise OSError("archive ended before the advertised length")
                        self.wfile.write(chunk)
                        remaining -= len(chunk)
            except (OSError, subprocess.SubprocessError) as error:
                self.close_connection = True
                print(f"marble_netboot_transfer=failed|id={args.run_id}|reason={error}", flush=True)
                return
            print(f"marble_netboot_transfer=complete|id={args.run_id}|bytes={archive_bytes}", flush=True)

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
        print(f"marble_netboot_archive_server=ready|id={args.run_id}|bytes={archive_bytes}", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
