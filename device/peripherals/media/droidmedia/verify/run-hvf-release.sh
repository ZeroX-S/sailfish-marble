#!/bin/sh
# Run from the workspace root after preparing the Lima image.
set -eu
[ "$#" -eq 1 ] || { echo "usage: $0 EVIDENCE_DIRECTORY" >&2; exit 2; }
evidence=$1
mkdir -p "$evidence"
pack="$PWD/work/builds/droidmedia-v1"
q=$(mktemp -d "$pack/.hvf-release.XXXXXX")
cleanup() {
    for file in root.img Image; do
        [ ! -f "$q/$file" ] || unlink "$q/$file"
    done
    rmdir "$q"
}
trap cleanup 0
base=/var/lib/marble-hadk
limactl copy "marble-hadk:$base/build-droidmedia-v1/hvf-release.img" "$q/root.img"
limactl copy "marble-hadk:$base/marble-core-pidns/arch/arm64/boot/Image" "$q/Image"
. device/peripherals/camera/run-timeout.sh
export TMPDIR="$q"
boot() {
    run_timeout "$1" qemu-system-aarch64 -machine virt,accel=hvf -cpu host -smp 3 -m 2048 \
        -nodefaults -display none -nic none -monitor none -serial stdio -no-reboot \
        -device qemu-xhci,id=xhci \
        -drive file="$q/root.img",snapshot="$2",if=none,format=raw,id=sf \
        -device usb-storage,bus=xhci.0,drive=sf -kernel "$q/Image" \
        -append "console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw init=/usr/lib/systemd/systemd systemd.unit=$3 systemd.show_status=0 loglevel=3 $4"
}
boot 85 off marble-check.service marble.seed > "$evidence/hvf-marble-release-seed.log" 2>&1
grep -q '^qemu_preinstalled=passed' "$evidence/hvf-marble-release-seed.log"
grep -q '^codec_rpm_transaction_and_mock=passed' "$evidence/hvf-marble-release-seed.log"
log=$evidence/hvf-marble-release.log
boot 245 on multi-user.target '' > "$log" 2>&1
for marker in camera_v2_codec_packages_present qemu_boot_prewarm qemu_direct_sailjail \
              qemu_viewfinder_v2 codec_sailjail_and_routes codec_rpm_rollback \
              gst_droid_vp9_encode gst_droid_aac_encode; do
    grep -q "^$marker=passed" "$log"
done
grep -q '^jolla_camera_still=.*\.jpg|bytes=[1-9]' "$log"
grep -q '^gst_sandbox_uid=100000|seccomp=2|nonewprivs=1' "$log"
for pipeline in explicit playbin; do
    for codec in h264 vp9; do
        grep -q "^codec_case=$pipeline|file=$codec|status=0" "$log"
    done
done
test "$(grep -c '^broker_v4l2_mock=passed' "$log")" -eq 5
python3 - "$evidence" <<'PY'
import base64
from pathlib import Path
import re
import sys

evidence = Path(sys.argv[1])
log_path = evidence / "hvf-marble-release.log"
log = log_path.read_text(errors="replace")
boundaries = r"^evidence_begin=([\w.-]+)\n([A-Za-z0-9+/=\n]+)\nevidence_end=\1$"

def extract(match):
    artifact = "marble-release-" + match[1]
    (evidence / artifact).write_bytes(base64.b64decode(match[2]))
    return "evidence_file=" + artifact

log_path.write_text(re.sub(boundaries, extract, log, flags=re.M))
if not (evidence / "marble-release-rear-still.jpg").is_file():
    raise SystemExit("Camera release JPEG was not exported")
PY
