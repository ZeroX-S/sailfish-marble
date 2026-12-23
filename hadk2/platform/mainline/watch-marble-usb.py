#!/usr/bin/env python3
"""Watch the Mac's Marble USB transport without changing the phone state."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from http.client import HTTPException
from pathlib import Path
import re
import socket
import subprocess
import tempfile
import time
from urllib.error import URLError
from urllib.request import ProxyHandler, build_opener


PHONE = "192.168.231.1"
GADGET = re.compile(r"(Redmi Note 12 Turbo|Marble USB witness|USB download gadget)")
HTTP = build_opener(ProxyHandler({}))
HANDOFF = re.compile(rb"marble_halium_phone_stage=handoff\|id=[0-9a-f]{16}"
                     rb"\|boot_id=[0-9a-f-]{36}\|root=switch-root\|sha256=[0-9a-f]{64}")
RUNTIME_LOGS = ("runtime-health.log", "diagnostic-kernel.log", "android-kmsg.log", "halium.log")


def command(*args, timeout=4):
    try:
        return subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(args, 124, "", "")


def ed25519(result):
    return {
        fields[2]
        for line in result.stdout.splitlines()
        if not line.startswith("#")
        and len(fields := line.split()) >= 3
        and fields[1] == "ssh-ed25519"
    }


def usb_route():
    tree = command("ioreg", "-p", "IOUSB", "-w", "0").stdout
    route = command("route", "-n", "get", PHONE).stdout
    return GADGET.findall(tree), re.search(r"interface:\s+(en\d+)\b", route)


def http_bytes(path, limit):
    try:
        with HTTP.open(f"http://{PHONE}:8080/{path}", timeout=2) as response:
            return response.read(limit + 1)
    except (OSError, URLError, HTTPException):
        return b""


def ssh_banner():
    try:
        peer = socket.create_connection((PHONE, 2222), timeout=2)
    except TimeoutError:
        return "connect-timeout"
    except OSError:
        return "connect-error"
    with peer:
        try:
            with peer.makefile("rb") as stream:
                return "received" if stream.readline(256).startswith(b"SSH-") else "missing"
        except TimeoutError:
            return "banner-timeout"
        except OSError:
            return "read-error"


def save_snapshots(output, expected, workers):
    limit = 256 * 1024
    pending = {name: workers.submit(http_bytes, name, limit) for name in RUNTIME_LOGS}
    reports = {name: result.result() for name, result in pending.items()}
    if http_bytes("status", 4096).strip() != expected:
        return "identity-lost"
    for name, body in reports.items():
        if 0 < len(body) <= limit:
            temporary = output / (name + ".new")
            temporary.write_bytes(body)
            temporary.replace(output / name)
    return ",".join(name for name, body in reports.items() if 0 < len(body) <= limit) or "none"


def observe_runtime(trial, seconds):
    expected = (trial / "status.log").read_bytes().strip()
    if not HANDOFF.fullmatch(expected):
        raise ValueError("expected a recorded physical RAM switch_root handoff")
    output = Path(tempfile.mkdtemp(prefix="runtime-watch-", dir=trial))
    (output / "status.log").write_bytes(expected + b"\n")
    print(f"marble_runtime_watch=ready|output={output}", flush=True)
    deadline = time.monotonic() + seconds
    previous = None
    with (output / "timeline.log").open("w") as timeline, ThreadPoolExecutor(max_workers=4) as workers:
        while time.monotonic() < deadline:
            candidates, interface = usb_route()
            snapshots = "not-requested"
            if "Marble USB witness" not in candidates:
                current = "witness=usb-absent"
            elif not interface:
                current = "witness=no-ecm-route"
            else:
                status = http_bytes("status", 4096).strip()
                if status and status != expected:
                    current = "witness=identity-mismatch"
                else:
                    icmp = workers.submit(command, "ping", "-c", "1", "-W", "1000", PHONE)
                    banner = workers.submit(ssh_banner)
                    current = (f"witness=usb|interface={interface[1]}|"
                               f"icmp={'reply' if icmp.result().returncode == 0 else 'no-reply'}|"
                               f"http={'same-boot' if status else 'unavailable'}|ssh-banner={banner.result()}")
                    if status:
                        snapshots = save_snapshots(output, expected, workers)
            stamp = datetime.now().astimezone().isoformat(timespec="seconds")
            event = f"{stamp} marble_runtime={current}"
            print(f"{event}|snapshots={snapshots}", file=timeline, flush=True)
            if current != previous:
                print(event, flush=True)
                previous = current
            time.sleep(min(5, max(0, deadline - time.monotonic())))


def inspect(args, v9_keys):
    candidates, interface = usb_route()
    if interface and any(name != "USB download gadget" for name in candidates):
        status = http_bytes("status", 4096).decode("ascii", "replace").strip()
        phase = re.match(r"(marble_[a-z0-9_]+=[a-z-]+)\|id=([0-9a-f]{16})\|", status)
        boot_id = re.search(r"(?:^|\|)boot_id=([0-9a-f-]{36})(?:\||$)", status)
        if phase and boot_id:
            return f"ram-http|{phase[1]}|id={phase[2]}|boot_id={boot_id[1]}"
        keys = ed25519(command("ssh-keyscan", "-T", "2", "-t", "ed25519", PHONE))
        if keys and keys == v9_keys:
            return f"installed-ssh-host-verified|interface={interface[1]}"
        return f"ecm-no-verified-endpoint|interface={interface[1]}"

    if args.skip_fastboot:
        return "usb-present-no-verified-ecm" if candidates else "no-marble-usb"
    listed = command("fastboot", "devices").stdout.splitlines()
    serials = [fields[0] for line in listed if len(fields := line.split()) >= 2
               and fields[1] == "fastboot"]
    if args.serial in serials:
        product = command("fastboot", "-s", args.serial, "getvar", "product")
        if not product.returncode and "product: marble" in (product.stdout + product.stderr).splitlines():
            return "stock-fastboot-verified"
    if len(serials) == 1 and "USB download gadget" in candidates:
        version = command("fastboot", "-s", serials[0], "getvar", "version-bootloader")
        if not version.returncode and re.search(r"^version-bootloader:\s+U-Boot\b",
                                                version.stdout + version.stderr, re.M):
            return "uboot-fastboot-verified"
    if serials or candidates:
        return "usb-present-no-verified-control"
    return "no-marble-usb"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", help="known original Marble Fastboot serial")
    parser.add_argument("--known-hosts", type=Path, help="previously pinned v9 SSH key")
    parser.add_argument("--runtime-trial", type=Path,
                        help="monitor an existing RAM trial and retain its last readable logs")
    parser.add_argument("--seconds", type=int, default=180)
    parser.add_argument("--skip-fastboot", action="store_true",
                        help="leave Fastboot polling to the RAM boot launcher")
    args = parser.parse_args()
    if args.seconds < 1:
        parser.error("--seconds must be positive")
    if args.runtime_trial:
        if args.serial or args.known_hosts or args.skip_fastboot:
            parser.error("--runtime-trial monitors only the recorded RAM session")
        try:
            observe_runtime(args.runtime_trial, args.seconds)
        except (OSError, ValueError) as error:
            parser.exit(1, f"marble_runtime_watch=blocked|reason={error}\n")
        return
    if not (args.serial and args.known_hosts):
        parser.error("--serial and --known-hosts are required for USB transport discovery")
    v9_keys = ed25519(command("ssh-keygen", "-F", PHONE, "-f", args.known_hosts))
    if len(v9_keys) != 1:
        parser.error("expected one pinned ED25519 key for installed v9")
    deadline = time.monotonic() + args.seconds
    previous = None
    while time.monotonic() < deadline:
        current = inspect(args, v9_keys)
        if current != previous:
            print(f"{datetime.now().astimezone().isoformat(timespec='seconds')} marble_usb={current}",
                  flush=True)
            previous = current
        if deadline - time.monotonic() > 0:
            time.sleep(2)


if __name__ == "__main__":
    main()
