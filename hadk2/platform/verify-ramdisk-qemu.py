#!/usr/bin/env python3
"""Verify boot markers with an ARM64 kernel and a ramdisk in a diskless VM."""

import argparse
from pathlib import Path
import select
import subprocess
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--kernel", required=True, type=Path)
    parser.add_argument("--ramdisk", required=True, type=Path)
    parser.add_argument("--log", required=True, type=Path)
    parser.add_argument("--expect", required=True, action="append")
    parser.add_argument("--cmdline", default="console=ttyAMA0 panic=10 systemd.unified_cgroup_hierarchy=0")
    parser.add_argument("--memory", type=int, default=1024, help="Guest RAM in MiB")
    parser.add_argument("--timeout", type=int, help="Override the QEMU deadline in seconds")
    parser.add_argument("--wait-reboot", action="store_true", help="Require the guest to reboot on its own.")
    args = parser.parse_args()
    if args.memory <= 0:
        parser.error("--memory must be positive")
    if args.timeout is not None and args.timeout <= 0:
        parser.error("--timeout must be positive")
    expected = {marker.encode() for marker in args.expect}
    command = [
        "qemu-system-aarch64", "-machine", "virt,accel=tcg", "-cpu", "cortex-a57",
        "-m", str(args.memory), "-display", "none", "-monitor", "none", "-serial", "stdio", "-no-reboot",
        "-kernel", str(args.kernel), "-initrd", str(args.ramdisk), "-append",
        args.cmdline,
    ]
    deadline = time.monotonic() + (args.timeout or (110 if args.wait_reboot else 30))
    seen = b""
    rebooted = False
    with args.log.open("wb") as log, subprocess.Popen(
        command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, bufsize=0
    ) as qemu:
        try:
            while (expected or args.wait_reboot) and time.monotonic() < deadline:
                if not select.select([qemu.stdout], [], [], 0.5)[0]:
                    continue
                chunk = qemu.stdout.read(4096)
                if not chunk:
                    break
                log.write(chunk)
                seen = (seen + chunk)[-8192:]
                expected = {marker for marker in expected if marker not in seen}
            if args.wait_reboot and not expected:
                try:
                    rebooted = qemu.wait(timeout=max(deadline - time.monotonic(), 0)) == 0
                except subprocess.TimeoutExpired:
                    pass
        finally:
            if qemu.poll() is None:
                qemu.terminate()
                try:
                    qemu.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    qemu.kill()
    if expected:
        for marker in sorted(expected):
            print(f"missing: {marker.decode()}")
        return 1
    if args.wait_reboot and not rebooted:
        print("guest reboot did not exit QEMU successfully")
        return 1
    for marker in args.expect:
        print(marker)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
