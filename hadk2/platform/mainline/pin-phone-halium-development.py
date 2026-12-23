#!/usr/bin/env python3
"""Pin the SSH host key published by the selected Marble RAM development boot."""

import argparse
import base64
import hashlib
import ipaddress
from pathlib import Path
import re
import struct
from urllib.error import URLError
from urllib.parse import urljoin
from urllib.request import ProxyHandler, build_opener
from uuid import UUID


def fields(text):
    return dict(field.split("=", 1) for field in text.decode("ascii").strip().split("|"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_id")
    parser.add_argument("prior_boot_id", type=UUID)
    parser.add_argument("known_hosts", type=Path)
    parser.add_argument("--status-url", default="http://192.168.231.1:8080/")
    parser.add_argument("--ssh-host", type=ipaddress.ip_address, default="192.168.231.1")
    parser.add_argument("--ssh-port", type=int, default=2222)
    parser.add_argument("--profile", choices=("physical", "qemu-virtio"), default="physical")
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9a-f]{16}", args.run_id) or not 1 <= args.ssh_port <= 65535:
        parser.error("expected a hexadecimal run ID and a valid SSH port")

    opener = build_opener(ProxyHandler({}))

    def read(name):
        with opener.open(urljoin(args.status_url, name), timeout=3) as response:
            data = response.read(4097)
        if len(data) > 4096:
            raise ValueError(f"oversized USB report {name}")
        return data

    try:
        status = fields(read("status"))
        pin = fields(read("ssh-session"))
        key = read("ssh-host-key.pub")
        boot_id = UUID(status["boot_id"])
        board = "marble" if args.profile == "physical" else "other"
        if (status.get("marble_halium_phone_stage") != "handoff"
                or pin.get("marble_mainline_halium_development") != "ssh-ready"
                or pin.get("profile") != args.profile or pin.get("board") != board
                or status.get("id") != args.run_id or pin.get("id") != args.run_id
                or UUID(pin["boot_id"]) != boot_id or boot_id == args.prior_boot_id
                or fields(read("status")) != status):
            raise ValueError("SSH host key report belongs to a different boot")
        if hashlib.sha256(key).hexdigest() != pin.get("host_key_sha256"):
            raise ValueError("SSH host key digest mismatch")
        parts = key.decode("ascii").strip().split(maxsplit=2)
        if len(parts) < 2 or parts[0] != "ssh-ed25519" or key.count(b"\n") != 1:
            raise ValueError("expected one Ed25519 public SSH host key")
        public = base64.b64decode(parts[1], validate=True)
        prefix = struct.pack(">I", 11) + b"ssh-ed25519" + struct.pack(">I", 32)
        if not public.startswith(prefix) or len(public) != len(prefix) + 32:
            raise ValueError("invalid Ed25519 public SSH host key")
        with args.known_hosts.open("x", encoding="ascii") as output:
            output.write(f"[{args.ssh_host}]:{args.ssh_port} {parts[0]} {parts[1]}\n")
        print(f"marble_mainline_halium_ssh_pin=ready|board={board}|id={args.run_id}|boot_id={boot_id}")
    except (KeyError, OSError, URLError, ValueError) as error:
        parser.exit(1, f"marble_mainline_halium_ssh_pin=blocked|reason={error}\n")


if __name__ == "__main__":
    main()
