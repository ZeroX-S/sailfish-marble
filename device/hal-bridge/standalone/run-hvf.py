#!/usr/bin/env python3
"""Run the exact Marble kernel in Apple HVF using an isolated USB fixture."""
import argparse
import hashlib
from pathlib import Path
import shlex
import subprocess
import sys

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--kernel", required=True, type=Path)
parser.add_argument("--fixture", required=True, type=Path)
parser.add_argument("--log", required=True, type=Path)
args = parser.parse_args()
command = [
    "qemu-system-aarch64", "-machine", "virt,accel=hvf", "-cpu", "host", "-smp", "3", "-m", "3584",
    "-nodefaults", "-display", "none", "-nic", "none", "-monitor", "none", "-serial", "stdio",
    "-no-reboot", "-device", "qemu-xhci,id=xhci",
    "-drive", f"file={args.fixture / 'fixture.ext4'},if=none,format=raw,readonly=on,id=hal",
    "-device", "usb-storage,bus=xhci.0,drive=hal",
    "-kernel", str(args.kernel), "-initrd", str(args.fixture / "initramfs.cpio.gz"),
    "-append", "console=ttyAMA0 rdinit=/init loglevel=5",
]
with args.kernel.open("rb") as stream:
    digest = hashlib.file_digest(stream, "sha256").hexdigest()
with args.log.open("wb") as stream:
    stream.write(f"kernel_sha256={digest}\n{shlex.join(command)}\n".encode())
    stream.flush()
    result = subprocess.run(command, stdin=subprocess.DEVNULL, stdout=stream, stderr=subprocess.STDOUT, timeout=360)
log = args.log.read_text(errors="replace").replace("\r", "")
if (result.returncode != 0 or "MARBLE_STANDALONE_HAL_QEMU_FAIL" in log
        or "\nMARBLE_STANDALONE_HAL_QEMU_PASS\n" not in log or "reboot: Power down" not in log):
    sys.exit(f"HVF verification failed. See {args.log}.")
print(f"Apple HVF verified. See {args.log}.")
