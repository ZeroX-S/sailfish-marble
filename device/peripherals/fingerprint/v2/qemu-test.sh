#!/bin/sh
set -eu
cd /var/lib/marble-hadk/build-fingerprint-v2
export TMPDIR=$PWD/tmp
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
cp ../build-fingerprint/paired/drivers/input/fingerprint/goodix_tee/goodix_tee.ko "$g/"
cp bin/gk-test "$g/gk-test"
cp src/ssd-view src/start-trial src/gbinder.conf "$p/"
mkdir -p "$g/usr/bin" "$g/etc"
ln -sf /bin/unshare "$g/usr/bin/unshare"
printf 'root:x:0:0:root:/:/bin/sh\n' >"$g/etc/passwd"
printf 'root:x:0:\n' >"$g/etc/group"
while read -r hash path; do
    target="$g/mnt/marble-hal/$path"
    mkdir -p "${target%/*}"
    cp "ota/$path" "$target"
done <bin/OTA-SHA256SUMS
mkdir -p "$g/mnt/marble-hal/firmware_mnt/image"
cp ota/firmware_mnt/image/gfmar.* "$g/mnt/marble-hal/firmware_mnt/image/"
if [ "${1:-}" = fixture ]; then
    a=../android-source
    cc -fPIC -shared -O2 -Wall -Wextra -Werror -nostdlib -fno-stack-protector \
        -I"$a/hardware/libhardware/include_all" -I"$a/system/core/libcutils/include" \
        -I"$a/system/core/libsystem/include" src/qemu-fingerprint.c -o tmp/fixture.so
    cp /tmp/marble-qml-core/run-qml-core "$g/test-qml"
    cp src/qemu-sensor.qml "$g/test-sensor.qml"
    touch "$g/session-fixture"
    file=vendor/lib64/hw/fingerprint.goodix.default.so
    cp tmp/fixture.so "$g/mnt/marble-hal/$file"
    (cd "$g/mnt/marble-hal"; sha256sum "$file") >fixture.hash
    sed "\\| $file\$|d" bin/OTA-SHA256SUMS > "$p/OTA-SHA256SUMS"
    cat fixture.hash >>"$p/OTA-SHA256SUMS"
    # Replace only the upstream peer for the controlled transport case.
    sed 's@^"\$p/fp-runtime" enter "\$root" gatekeeper .*@cp /gk-test "$root/fixture"\
chroot "$root" /fixture serve /dev/hwbinder \&@' bin/run-hal >"$p/run-hal"
else
    rm -f "$g/session-fixture"
fi
if [ "${1:-}" = qti-protocol ]; then
    # An explicit readiness input to isolate the original QTI startup path.
    # This property image exists only in the guest archive for this test.
    sed "/^Path(sys.argv\[2\])/i properties['vendor.sys.listeners.registered']='true'" src/properties.py >tmp/test-properties.py
    python3 tmp/test-properties.py ota/vendor/build.prop "$p/hal.properties"
fi
if [ "${1:-}" = ota ] || [ "${1:-}" = qti-protocol ]; then
    mkdir -p "$g/lib/aarch64-linux-gnu"
    cp -L /lib/ld-linux-aarch64.so.1 "$g/lib/"
    cp -L /lib/aarch64-linux-gnu/libc.so.6 "$g/lib/aarch64-linux-gnu/"
    cp /usr/bin/strace "$g/"
    # Only namespace and path operations. Never capture read, write or ioctl payloads.
    sed 's@^"\$p/fp-runtime" enter "\$root" gatekeeper @/strace -f -e trace=openat,access -o /gk.trace "$p/fp-runtime" enter "$root" gatekeeper @' bin/run-hal >"$p/run-hal"
fi
for tool in /usr/sbin/dmsetup /usr/sbin/losetup /usr/sbin/blockdev /usr/bin/flock; do
    mkdir -p "$g${tool%/*}"
    cp "$tool" "$g$tool"
    ldd "$tool" | awk '/=> \// {print $3} /^[[:space:]]*\/lib\// {print $1}' |
    while read -r lib; do mkdir -p "$g${lib%/*}"; cp -L "$lib" "$g$lib"; done
done
mkdir -p "$g/lib"
cp -L /lib/ld-linux-aarch64.so.1 "$g/lib/"
if [ ! -e tmp/ssd-origin.img ]; then
    truncate -s 4M tmp/ssd-origin.img
    printf 'label: gpt\nstart=2048,size=256,name="ssd"\n' | sfdisk tmp/ssd-origin.img >/dev/null
fi
printf '%s\n' "${1:-ota}" >"$g/test-mode"
(cd "$g"; find . -print | cpio -o -H newc --quiet) >tmp/guest.cpio
gzip -1 -c tmp/guest.cpio >tmp/guest.gz
t=../marble-proper-v1/tools
LD_LIBRARY_PATH="$t/usr/lib/aarch64-linux-gnu" timeout 90 "$t/usr/bin/qemu-system-aarch64" \
    -L "$t/usr/share/qemu" -machine virt,accel=tcg -cpu cortex-a57 -smp 2 -m 900 \
    -nodefaults -display none -nic none -monitor none -serial stdio -no-reboot \
    -device qemu-xhci,id=xhci -drive file=../build-fingerprint/sf.img,snapshot=on,if=none,format=raw,id=sf -device usb-storage,bus=xhci.0,drive=sf \
    -drive file=tmp/ssd-origin.img,readonly=on,if=none,format=raw,id=ssd -device usb-storage,bus=xhci.0,drive=ssd \
    -kernel ../marble-core-pidns/arch/arm64/boot/Image -initrd tmp/guest.gz \
    -append 'console=ttyAMA0 rdinit=/init loglevel=4' >"evidence/qemu-${1:-ota}.txt" 2>&1
grep -q '^FP_QEMU_PASS' "evidence/qemu-${1:-ota}.txt"
