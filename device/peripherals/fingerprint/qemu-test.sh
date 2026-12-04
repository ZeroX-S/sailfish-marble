#!/bin/sh
set -eu
cd /var/lib/marble-hadk/build-fingerprint
g=guest
p=$g/usr/libexec/marble-fingerprint
mkdir -p "$p" "$g/bin" "$g/proc" "$g/sys" "$g/dev" "$g/run" "$g/tmp" "$g/mnt/marble-hal"
cp /bin/busybox "$g/bin/"
ln -sf busybox "$g/bin/sh"
cp src/qemu-init "$g/init"
cp src/qemu-sailfish "$g/"
cp src/run-hal "$p/"
chmod 0755 "$g/init" "$p/run-hal"
cp bin/* "$p/"
cp paired/drivers/input/fingerprint/goodix_tee/goodix_tee.ko "$g/"
cp /tmp/marble-sol-hal/qemu/test/receive-logdw "$g/"
while read -r hash path; do
    target="$g/mnt/marble-hal/$path"
    mkdir -p "${target%/*}"
    cp "ota/$path" "$target"
done <bin/OTA-SHA256SUMS
mkdir -p "$g/mnt/marble-hal/firmware_mnt/image"
cp ota/modem/image/gfmar.* "$g/mnt/marble-hal/firmware_mnt/image/"
if [ "${1:-}" = fixture ]; then
    touch "$g/session-fixture"
    file=vendor/lib64/hw/fingerprint.goodix.default.so
    cp fixture.so "$g/mnt/marble-hal/$file"
    (cd "$g/mnt/marble-hal"; sha256sum "$file") >fixture.hash
    sed "\\| $file\$|d" bin/OTA-SHA256SUMS > "$p/OTA-SHA256SUMS"
    cat fixture.hash >>"$p/OTA-SHA256SUMS"
else
    rm -f "$g/session-fixture"
fi
(cd "$g"; find . -print | cpio -o -H newc --quiet) >tmp/guest.cpio
gzip -1 -c tmp/guest.cpio >tmp/guest.gz
t=../marble-proper-v1/tools
LD_LIBRARY_PATH="$t/usr/lib/aarch64-linux-gnu" timeout 65 "$t/usr/bin/qemu-system-aarch64" \
    -L "$t/usr/share/qemu" -machine virt,accel=tcg -cpu cortex-a57 -smp 2 -m 900 \
    -nodefaults -display none -nic none -monitor none -serial stdio -no-reboot \
    -device qemu-xhci,id=xhci -drive file=sf.img,snapshot=on,if=none,format=raw,id=sf -device usb-storage,bus=xhci.0,drive=sf \
    -kernel ../marble-core-pidns/arch/arm64/boot/Image -initrd tmp/guest.gz \
    -append 'console=ttyAMA0 rdinit=/init loglevel=4' >"evidence/qemu-${1:-ota}.txt" 2>&1
grep -q '^FP_QEMU_PASS' "evidence/qemu-${1:-ota}.txt"
