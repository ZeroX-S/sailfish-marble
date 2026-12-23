#!/usr/bin/env python3
"""Run a bounded phone probe with the boot ID and SSH key from a known session."""
import argparse
from pathlib import Path
import re
import shlex
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--session", required=True, type=Path)
    parser.add_argument("--key", required=True, type=Path)
    parser.add_argument("--host", required=True)
    parser.add_argument("--port", type=int, default=2222)
    parser.add_argument("--mode", choices=("check", "connected", "cold-off", "ui-suite", "ui-off", "ui-on"), default="check")
    parser.add_argument("--service", help="Existing saved ConnMan Wi-Fi object path")
    parser.add_argument("--touch", help="Absolute path to the verified phone-side touch helper")
    parser.add_argument("--touch-sha256")
    args = parser.parse_args()
    status = (args.session / "boot/status.log").read_text()
    identity = re.fullmatch(r"marble_halium_phone_stage=handoff\|id=([a-f0-9]+)\|boot_id=([a-f0-9-]{36})\|[^\n]+\n?", status)
    if not identity:
        parser.error("session has no unique physical handoff identity")
    run, boot = identity.groups()
    if not re.fullmatch(r"[a-zA-Z0-9_.:-]+", args.host) or not 1 <= args.port <= 65535:
        parser.error("invalid SSH endpoint")
    key = args.key.resolve(strict=True)
    known_hosts = (args.session / "boot/known_hosts").resolve(strict=True)
    remote_args = [boot, run, args.mode]
    if args.mode.startswith("ui-"):
        if not (args.service and re.fullmatch(r"/net/connman/service/wifi_[a-zA-Z0-9_]+_managed_psk", args.service)):
            parser.error("UI probes require an existing --service object path")
        if not (args.touch and re.fullmatch(r"/run/[a-zA-Z0-9_./-]+", args.touch)):
            parser.error("UI probes require a verified --touch helper under /run")
        if not (args.touch_sha256 and re.fullmatch(r"[a-f0-9]{64}", args.touch_sha256)):
            parser.error("UI probes require --touch-sha256")
        remote_args.extend((args.service, args.touch, args.touch_sha256))
    script = Path(__file__).with_name("phone-wifi-control-probe.sh").read_bytes()
    ssh = ["ssh", "-T", "-i", str(key), "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes",
           "-o", "ConnectTimeout=5", "-o", "StrictHostKeyChecking=yes",
           "-o", f"UserKnownHostsFile={known_hosts}", "-o", "ServerAliveInterval=4",
           "-o", "ServerAliveCountMax=3", "-p", str(args.port), f"root@{args.host}",
           shlex.join(["/bin/sh", "-s", "--", *remote_args])]
    try:
        return subprocess.run(ssh, input=script, timeout=240 if args.mode.startswith("ui-") else 60).returncode
    except subprocess.TimeoutExpired:
        print(f"marble_wifi_probe=blocked|mode={args.mode}|reason=host-timeout", flush=True)
        return 124


if __name__ == "__main__":
    raise SystemExit(main())
