#!/bin/sh
# Boot the codec acceptance guest from the workspace root.
set -eu
[ "$#" -eq 1 ] || { echo "usage: $0 OUTPUT_LOG" >&2; exit 2; }
log=$1
base=/var/lib/marble-hadk
q=$(mktemp -d "$PWD/work/builds/droidmedia-v1/.qemu-codec.XXXXXX")
cleanup() {
    for name in root.img Image; do
        [ ! -f "$q/$name" ] || unlink "$q/$name"
    done
    rmdir "$q"
}
trap cleanup 0
limactl copy "marble-hadk:$base/build-droidmedia-v1/hvf-codec.img" "$q/root.img"
limactl copy "marble-hadk:$base/marble-core-pidns/arch/arm64/boot/Image" "$q/Image"
export TMPDIR="$q"
. device/peripherals/camera/run-timeout.sh
run_timeout 135 qemu-system-aarch64 -machine virt,accel=hvf -cpu host -smp 3 -m 2048 \
    -nodefaults -display none -nic none -monitor none -serial stdio -no-reboot \
    -device qemu-xhci,id=xhci -drive file="$q/root.img",snapshot=on,if=none,format=raw,id=sf \
    -device usb-storage,bus=xhci.0,drive=sf -kernel "$q/Image" \
    -append 'console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw init=/usr/lib/systemd/systemd systemd.unit=worker9a-ipc-audit.service systemd.show_status=0 loglevel=3' \
    > "$log" 2>&1
grep -q '^codec_rpm_rollback=passed' "$log"
grep -q '^codec_case=explicit|file=h264|status=0' "$log"
grep -q '^codec_case=explicit|file=vp9|status=0' "$log"
grep -q '^gst_droid_aac_encode=passed' "$log"
