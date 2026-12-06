#!/bin/sh
# Run from the repository root after staging the install bundle.
set -eu
w=/var/lib/marble-hadk/build-p10-camera-capture
p=work/builds/camera-capture-v3
q=$(mktemp -d "$p/.qemu-hvf.XXXXXX")
e=$p/evidence
mkdir -p "$e"
cleanup() {
    rm -f "$q/root.img" "$q/Image"
    rmdir "$q"
    limactl shell marble-hadk -- sudo rm -f "$w/hvf-v3.img"
}
trap cleanup 0
v=device/peripherals/camera/viewfinder
COPYFILE_DISABLE=1 tar --no-xattrs -cf - -C "$v" verify camera-wire.h |
    limactl shell marble-hadk -- tar -xf - -C "$w"
COPYFILE_DISABLE=1 tar --no-xattrs -cf - -C work/builds --exclude='*/.qemu-hvf.*' --exclude='*/evidence' camera-capture-v3 |
    limactl shell marble-hadk -- sudo tar -xf - -C "$w/root/opt"
limactl shell marble-hadk -- sudo mkdir -p "$w/root/opt/capture-codecs"
COPYFILE_DISABLE=1 tar --no-xattrs -cf - -C work/builds/marble-hardening-v1/rpms . |
    limactl shell marble-hadk -- sudo tar -xf - -C "$w/root/opt/capture-codecs"
limactl shell marble-hadk -- sudo sh -c 'cd /var/lib/marble-hadk/build-p10-camera-capture &&
    sh verify/setup-fixture.sh && sh verify/check-probe.sh && sh verify/build-checks.sh &&
    sh verify/build-hvf-encoder.sh &&
    sh verify/prepare-guest.sh && truncate -s 2200M hvf-v3.img &&
    mkfs.ext4 -q -F -d root hvf-v3.img && chmod 644 hvf-v3.img' > "$e/lima-fixture.log" 2>&1
limactl copy marble-hadk:"$w/hvf-v3.img" "$q/root.img"
limactl copy marble-hadk:/var/lib/marble-hadk/marble-core-pidns/arch/arm64/boot/Image "$q/Image"
export TMPDIR="$PWD/$q"
. device/peripherals/camera/run-timeout.sh
boot() {
    run_timeout "$1" qemu-system-aarch64 -machine virt,accel=hvf -cpu host -smp 3 -m 2048 \
        -nodefaults -display none -nic none -monitor none -serial stdio -no-reboot -device qemu-xhci,id=xhci \
        -drive file="$q/root.img",snapshot="$2",if=none,format=raw,id=sf -device usb-storage,bus=xhci.0,drive=sf \
        -kernel "$q/Image" -append "console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw init=/usr/lib/systemd/systemd systemd.unit=$3 systemd.show_status=0 loglevel=3 $4"
}
# Install to the disposable disk, then cold-boot its enabled multi-user target.
boot 90 off marble-check.service marble.seed > "$e/qemu-hvf-seed.log" 2>&1
grep -q '^qemu_preinstalled=passed' "$e/qemu-hvf-seed.log"
rc=0
boot 300 on multi-user.target "${MARBLE_CAMERA_QEMU_APPEND:-marble.geometry}" > "$e/qemu-hvf.log" 2>&1 || rc=$?
python3 - "$e" <<'PY'
import base64
from pathlib import Path
import re
import sys

evidence = Path(sys.argv[1])
for name in ("rear-still.jpg", "front-still.jpg", "rear-flash.jpg", "rear-landscape.jpg",
             "front-landscape.jpg", "recording.mp4", "recording-openh264.mp4"):
    (evidence / name).unlink(missing_ok=True)
log = evidence / "qemu-hvf.log"
text = log.read_text(errors="replace")
for match in re.finditer(r"^evidence_begin=([\w.-]+)\n([A-Za-z0-9+/=\n]+)\nevidence_end=\1$", text, re.M):
    (evidence / match[1]).write_bytes(base64.b64decode(match[2]))
    text = text.replace(match[0], f"evidence_file={match[1]}")
log.write_text(text)
PY
tail -25 "$e/qemu-hvf.log"
test "$rc" -eq 0
grep -q '^qemu_capture_v3=passed' "$e/qemu-hvf.log"
python3 "$v/verify/verify-artifacts.py" "$e" > "$e/media-artifacts.txt"
