#!/bin/bash
# Run from the repository root against the prepared Lima image.
set -euo pipefail
[ "$#" = 1 ] || { echo "usage: $0 SERIAL_LOG" >&2; exit 2; }
scratch=work/builds/usb-moded-v1/audit-scratch
mkdir -p "$scratch"
limactl shell marble-hadk -- zstd -1c /var/lib/marble-hadk/build-p10-usb-moded/root.img |
    zstd -dc > "$scratch/root.img"
limactl shell marble-hadk -- cat /var/lib/marble-hadk/marble-core-pidns/arch/arm64/boot/Image > "$scratch/Image"
test "$(shasum -a 256 "$scratch/Image" | cut -d ' ' -f 1)" = da49d71e67f5545b70c68d5c4078e7ce674daed33c288e61209fa7f171643d67
python3 - "$scratch" "$1" <<'PY'
import subprocess
import sys
from pathlib import Path

scratch = Path(sys.argv[1])
args = [
    "qemu-system-aarch64", "-machine", "virt,accel=hvf,gic-version=3",
    "-cpu", "host", "-smp", "3", "-m", "2048",
    "-display", "none", "-serial", "stdio", "-monitor", "none", "-nic", "none",
    "-nodefaults", "-no-reboot", "-kernel", str(scratch / "Image"),
    "-append", "console=ttyAMA0 root=/dev/sda rw rootwait init=/usr/lib/systemd/systemd "
               "systemd.unit=multi-user.target systemd.log_target=console systemd.show_status=0 "
               "loglevel=4",
    "-device", "qemu-xhci,id=xhci",
    "-drive", f"file={scratch / 'root.img'},if=none,format=raw,snapshot=on,id=root",
    "-device", "usb-storage,bus=xhci.0,drive=root"
]
with open(sys.argv[2], "w") as serial:
    print(subprocess.check_output(["qemu-system-aarch64", "--version"], text=True), file=serial)
    print(args, file=serial, flush=True)
    subprocess.run(args, stdout=serial, stderr=subprocess.STDOUT, timeout=260, check=True)
PY

grep -qE 'guest.sh\[[0-9]+\]: MARBLE_USB_GUEST_EXIT=0' "$1"
if grep -qi 'Kernel panic' "$1"; then exit 1; fi
