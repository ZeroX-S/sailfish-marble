#!/bin/sh
# Run from Lima as root, with the staged release and mock binaries already built.
set -eu
base=${MARBLE_HADK_ROOT:-/var/lib/marble-hadk}
work=${VOICECALL_BUILD:-$base/build-voicecall-audio-v1}
p1=$base/build-peripherals-p1p2
qemu=$base/marble-proper-v1/tools
root=$work/test-root
image=$work/voicecall-qemu.img
serial=$work/qemu-serial.log
src=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

if [ ! -d "$root" ]; then
    cp -a --reflink=auto "$p1/fixture-development" "$root"
fi
mkdir -p "$root/test/mock" "$root/test/release"
cp -a "$work/release/." "$root/test/release/"
cp /usr/bin/busybox "$root/test/busybox"
cp "$work/mock-libpal.so" "$root/test/mock/libpal.so"
cp "$work/verify-voicecall" "$root/test/"
cp "$src/verify-in-guest.sh" "$root/test/"
cp "$p1/libasound_module_pcm_marble_pal.so" "$root/usr/lib64/alsa-lib/"
cp "$p1/parampkg/usr/lib64/pulse-17.0/modules/module-meego-parameters.so" "$root/usr/lib64/pulse-17.0/modules/"
cp "$work/p1/marble.pa" "$work/p1/x-maemo-match.table" "$root/etc/pulse/"
cp "$p1/fixture/etc/pulse/x-maemo-route.table" "$p1/fixture/etc/pulse/x-maemo-stream-restore.table" \
    "$p1/fixture/etc/pulse/x-maemo-sink-volume.table" "$root/etc/pulse/"
cp -a "$p1/fixture/var/lib/nemo-pulseaudio-parameters" "$root/var/lib/"

truncate -s 1536M "$image"
mkfs.ext4 -q -F -d "$root" "$image"
LD_LIBRARY_PATH="$qemu/usr/lib/aarch64-linux-gnu" "$qemu/usr/bin/qemu-system-aarch64" \
    -L "$qemu/usr/share/qemu" -machine virt,accel=tcg -cpu cortex-a57 -smp 2 -m 1300 \
    -nodefaults -display none -nic none -monitor none -serial stdio -no-reboot \
    -kernel "$base/marble-core-pidns/arch/arm64/boot/Image" \
    -device qemu-xhci,id=xhci -drive "file=$image,if=none,format=raw,id=fs" \
    -device usb-storage,bus=xhci.0,drive=fs \
    -append 'console=ttyAMA0 root=/dev/sda rw rootwait init=/test/verify-in-guest.sh loglevel=4' \
    > "$serial" 2>&1 &
pid=$!
# Give a failing guest a bounded lifetime using a shell watchdog.
(
    sleep 95 &
    sleeper=$!
    trap 'kill "$sleeper" 2>/dev/null || :; exit 0' TERM HUP INT
    wait "$sleeper" || exit 0
    kill "$pid" 2>/dev/null || :
) </dev/null >/dev/null 2>&1 &
watch=$!
result=0
wait "$pid" || result=$?
kill "$watch" 2>/dev/null || :
wait "$watch" 2>/dev/null || :
if [ "$result" -ne 0 ]; then tail -120 "$serial"; exit "$result"; fi
grep '^MARBLE_VOICECALL_QEMU_PASS' "$serial" || { tail -120 "$serial"; exit 1; }
