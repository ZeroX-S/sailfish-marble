#!/bin/sh
# Run from the workspace root against a disposable image containing the sealed payload.
set -eu
[ "$#" -eq 1 ] || { echo "usage: $0 OUTPUT_LOG" >&2; exit 2; }
log=$1
q=$(mktemp -d "$PWD/work/builds/droidmedia-v1/.hvf-installer.XXXXXX")
cleanup() {
    for file in root.img Image; do
        [ ! -f "$q/$file" ] || unlink "$q/$file"
    done
    rmdir "$q"
}
trap cleanup 0
base=/var/lib/marble-hadk
limactl copy "marble-hadk:$base/build-droidmedia-v1/hvf-installer.img" "$q/root.img"
limactl copy "marble-hadk:$base/marble-core-pidns/arch/arm64/boot/Image" "$q/Image"
. device/peripherals/camera/run-timeout.sh
export TMPDIR="$q"
run_timeout 105 qemu-system-aarch64 -machine virt,accel=hvf -cpu host -smp 3 -m 2048 \
    -nodefaults -display none -nic none -monitor none -serial stdio -no-reboot \
    -device qemu-xhci,id=xhci -drive file="$q/root.img",snapshot=on,if=none,format=raw,id=sf \
    -device usb-storage,bus=xhci.0,drive=sf -kernel "$q/Image" \
    -append 'console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw init=/usr/lib/systemd/systemd systemd.unit=worker9a-ipc-audit.service systemd.show_status=0 loglevel=3' \
    > "$log" 2>&1
grep -q '^marble_droidmedia_installer_hvf=passed' "$log"
