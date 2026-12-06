#!/usr/bin/env python3
"""Boot an isolated Stage 2 ext4/GPT fixture using Stage 1B's exact boot image."""
import argparse
import hashlib
from pathlib import Path
import runpy
import shlex
import subprocess
import sys

script = Path(__file__).resolve()
project = script.parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("scratch", type=Path)
parser.add_argument("log", type=Path)
args = parser.parse_args()
boot = project / "work/builds/cross-device-core-v1/boot-userdata-std-v5.img"
expected = boot.with_suffix(".img.sha256").read_text().split()[0]
data = boot.read_bytes()
if hashlib.sha256(data).hexdigest() != expected:
    sys.exit("Stage 1B boot image checksum mismatch")
std = runpy.run_path(str(project / "boot/pack-marble-std-v3.py"))
kernel, initrd = std["unpack"](data)
kernel_hash = hashlib.sha256(kernel).hexdigest()
if kernel_hash != std["KERNEL_SHA"]:
    sys.exit("Production kernel checksum mismatch")
image = args.scratch / "Image"
ramdisk = args.scratch / "initrd"
image.write_bytes(kernel)
ramdisk.write_bytes(initrd)
cmdline = data[44:1580].split(b"\0", 1)[0].decode("ascii")
cmd = [
    "qemu-system-aarch64", "-machine", "virt,accel=hvf,gic-version=3", "-cpu", "host",
    "-smp", "3", "-m", "3584", "-display", "none", "-serial", "stdio", "-monitor", "none",
    "-nodefaults", "-nic", "none", "-no-reboot", "-kernel", str(image), "-initrd", str(ramdisk),
    "-append", f"{cmdline} console=ttyAMA0 androidboot.slot_suffix=_a loglevel=5 systemd.show_status=1",
    "-device", "qemu-xhci,id=xhci",
    "-drive", f"file={args.scratch / 'marble-qemu.raw'},format=raw,if=none,id=fixture",
    "-device", "usb-storage,bus=xhci.0,drive=fixture",
]
with args.log.open("w") as output:
    image_dir = args.scratch.parent
    receipt = (image_dir / "SHA256SUMS").read_text().splitlines()[0]
    print(f"rootfs_sha256={receipt.split()[0]}", file=output)
    print(f"boot_v5_sha256={expected}\nkernel_sha256={kernel_hash}", file=output)
    print(subprocess.check_output(["qemu-system-aarch64", "--version"], text=True).splitlines()[0], file=output)
    print(shlex.join(cmd), file=output, flush=True)
    try:
        subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=output,
                       stderr=subprocess.STDOUT, timeout=250, check=True)
    except (subprocess.TimeoutExpired, subprocess.CalledProcessError) as error:
        sys.exit(f"HVF process failed. See {args.log}: {error}")
log = args.log.read_text(errors="replace")
for marker in (
    "marble_switch_root=exec|mode=userdata|init=/usr/lib/systemd/systemd",
    "marble_guest_hal=pass|source=standalone|super=absent",
    "marble_guest_rpm_verify=pass|scope=marble,sailjail,firejail,mesa-llvmpipe",
    "marble_guest_usb_policy=pass|udc=dummy_udc.0",
    "marble_sailjail=uid=100000|seccomp=2|no_new_privs=1",
    "MARBLE_RPMS_ROOTFS_QEMU_PASS", "marble_qemu_exit=0", "reboot: Power down",
):
    if marker not in log:
        sys.exit(f"Missing guest assertion {marker!r}. See {args.log}")
