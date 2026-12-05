#!/bin/sh
# Run on the Apple host. All package and service operations occur in the guest.
set -eu
[ "$#" -eq 1 ] || { echo "usage: $0 EVIDENCE_LOG" >&2; exit 2; }
log=$1
base=/var/lib/marble-hadk
work=$base/build-droidmedia-v1
pack=$PWD/work/builds/droidmedia-vpu-audit
q=$(mktemp -d "$pack/.qemu-software.XXXXXX")
cleanup() {
    for name in root.img Image; do
        [ ! -f "$q/$name" ] || unlink "$q/$name"
    done
    rmdir "$q"
}
trap cleanup 0
COPYFILE_DISABLE=1 tar --no-xattrs -cf - device/peripherals/media/droidmedia/verify/guest-codec.sh \
    device/peripherals/media/droidmedia/verify/guest-software-only.sh |
    limactl shell marble-hadk -- tar -C "$work" -xf -
limactl shell marble-hadk -- sudo sh -eu -s -- "$work" <<'PREPARE'
work=$1
root=$(mktemp -d "$work/software-only-root.XXXXXX")
cp -a --reflink=auto "$work/hvf-codec-root/." "$root/"
verify=$work/device/peripherals/media/droidmedia/verify
install -m 755 "$verify/guest-codec.sh" "$root/worker9a/guest-codec"
install -m 755 "$verify/guest-software-only.sh" "$root/usr/libexec/marble-droidmedia/guest-audit"
install -m 644 "$work/native-codec/marble-droidmedia-0.20260902.0-2.marble1.aarch64.rpm" "$root/worker9a/"
image=$(mktemp "$work/hvf-software.XXXXXX")
truncate -s 2200M "$image"
mkfs.ext4 -q -F -d "$root" "$image"
chmod 644 "$image"
mv "$image" "$work/hvf-software-only.img"
printf 'hvf_software_only_root=%s\n' "$root"
PREPARE
limactl copy "marble-hadk:$work/hvf-software-only.img" "$q/root.img"
limactl copy "marble-hadk:$base/marble-core-pidns/arch/arm64/boot/Image" "$q/Image"
export TMPDIR="$q"
. device/peripherals/camera/run-timeout.sh
run_timeout 125 qemu-system-aarch64 -machine virt,accel=hvf -cpu host -smp 3 -m 2048 \
    -nodefaults -display none -nic none -monitor none -serial stdio -no-reboot \
    -device qemu-xhci,id=xhci -drive file="$q/root.img",snapshot=on,if=none,format=raw,id=sf \
    -device usb-storage,bus=xhci.0,drive=sf -kernel "$q/Image" \
    -append 'console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw init=/usr/lib/systemd/systemd systemd.unit=worker9a-ipc-audit.service systemd.show_status=0 loglevel=3' \
    > "$log" 2>&1
grep -qx "$(printf 'MARBLE_DROIDMEDIA_SOFTWARE_ONLY_QEMU_PASS\r')" "$log"
