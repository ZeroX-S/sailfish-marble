#!/bin/sh
set -eu
cd /var/lib/marble-hadk/build-camera-viewfinder
t=../marble-proper-v1/tools
sh verify/prepare-guest.sh
sh verify/setup-fixture.sh
sh verify/check-probe.sh
image=$(mktemp "$PWD/test.XXXXXX")
trap 'rm -f "$image" "$image.log"' 0
truncate -s 2200M "$image"
mkfs.ext4 -q -F -d root "$image"
export TMPDIR=$PWD
. ./run-timeout.sh
LD_LIBRARY_PATH=$t/usr/lib/aarch64-linux-gnu
export LD_LIBRARY_PATH
run_timeout 540 "$t/usr/bin/qemu-system-aarch64" -L "$t/usr/share/qemu" \
    -machine virt -accel tcg,thread=single -icount shift=0,align=off,sleep=off -cpu cortex-a57 -smp 3 -m 1600 -nodefaults -display none \
    -nic none -monitor none -serial stdio -no-reboot -device qemu-xhci,id=xhci \
    -drive file="$image",snapshot=on,if=none,format=raw,id=sf -device usb-storage,bus=xhci.0,drive=sf \
    -kernel ../marble-core-pidns/arch/arm64/boot/Image \
    -append 'console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw init=/usr/lib/systemd/systemd systemd.unit=marble-check.service systemd.show_status=0 loglevel=3' > "$image.log" 2>&1
cat "$image.log"
grep -q 'qemu_viewfinder_v2=passed' "$image.log"
