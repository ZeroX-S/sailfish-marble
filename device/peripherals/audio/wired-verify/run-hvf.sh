#!/bin/bash
# macOS on Apple Silicon, with a prepared Lima guest image.
set -euo pipefail
export COPYFILE_DISABLE=1
src=$(cd -- "$(dirname -- "$0")" && pwd -P)
project=$(cd -- "$src/../../../.." && pwd -P)
output=$project/work/builds/audio-wired-v1
mkdir -p "$output/evidence"
scratch=$(mktemp -d "$output/.hvf.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
base=/var/lib/marble-hadk
limactl copy "marble-hadk:$base/marble-core-pidns/arch/arm64/boot/Image" "$scratch/Image"
limactl shell marble-hadk -- gzip -1c "$base/build-p10-audio-wired/guest.ext4" |
    gzip -dc > "$scratch/guest.ext4"
python3 - "$scratch" "$output/evidence/hvf-serial.log" <<'PY'
import platform
import subprocess
import sys

scratch, log = sys.argv[1:]
assert platform.system() == "Darwin" and platform.machine() == "arm64"
command = [
    "qemu-system-aarch64", "-machine", "virt,accel=hvf", "-cpu", "host",
    "-smp", "3", "-m", "1536", "-nodefaults", "-display", "none",
    "-nic", "none", "-monitor", "none", "-serial", "stdio", "-no-reboot",
    "-kernel", f"{scratch}/Image", "-device", "qemu-xhci,id=xhci",
    "-drive", f"file={scratch}/guest.ext4,if=none,format=raw,id=sf",
    "-device", "usb-storage,bus=xhci.0,drive=sf",
    "-append", "console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw init=/test/guest.sh loglevel=4",
]
with open(log, "w") as stream:
    print(subprocess.check_output(["qemu-system-aarch64", "--version"], text=True).strip(), file=stream)
    print("Apple Silicon virt,accel=hvf; ARM64 expected", file=stream, flush=True)
    subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT, timeout=90, check=True)
with open(log) as stream:
    if "MARBLE_AUDIO_WIRED_QEMU_PASS" not in stream.read().splitlines():
        sys.exit(f"Wired audio verification failed. See {log}")
print(log)
PY
