#!/usr/bin/env bash
# Run on Apple Silicon. The VM receives no networking or physical USB devices.
set -euo pipefail
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]
[[ $# == 1 ]]
out=$(cd "$1" && pwd)
base=/var/lib/marble-hadk
temp=$(mktemp -d "$out/.hvf.XXXXXXXX")
trap 'rm -rf -- "$temp"' EXIT
limactl shell marble-hadk -- sudo cat "$base/build-p10-haptics-fix/hvf.img.zst" |
    zstd -dq -o "$temp/hvf.img"
limactl shell marble-hadk -- sudo cat "$base/marble-core-pidns/arch/arm64/boot/Image" > "$temp/Image"
(
    printf 'accelerator=hvf\n'
    qemu-system-aarch64 --version
    shasum -a 256 "$temp/Image"
) > "$out/evidence/hvf-host.txt"

python3 - "$temp" "$out/evidence/hvf-serial.log" <<'PY'
from pathlib import Path
import subprocess
import sys

temp, log = map(Path, sys.argv[1:])
cmd = [
    "qemu-system-aarch64", "-machine", "virt,accel=hvf,gic-version=3",
    "-cpu", "host", "-smp", "3", "-m", "2048", "-nodefaults",
    "-display", "none", "-nic", "none", "-serial", "stdio", "-monitor", "none",
    "-no-reboot", "-kernel", str(temp / "Image"),
    "-device", "qemu-xhci,id=xhci",
    "-drive", f"file={temp / 'hvf.img'},format=raw,if=none,id=system,cache=unsafe",
    "-device", "usb-storage,bus=xhci.0,drive=system",
    "-append", "console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw "
               "init=/test/init loglevel=5 panic=2",
]
with log.open("w") as capture:
    subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=capture,
                   stderr=subprocess.STDOUT, check=True, timeout=95)
lines = log.read_text(errors="replace").splitlines()
if "MARBLE_HAPTICS_FIX_QEMU_PASS" not in lines:
    raise SystemExit("HVF guest did not complete its haptics gate")
if not any("Power down" in line for line in lines):
    raise SystemExit("HVF guest did not power off cleanly")
PY
