#!/bin/sh
# Matched-kernel systemd test on a disposable copy of the installer test root.
set -eu
cd /var/lib/marble-hadk/build-fingerprint-v2
export TMPDIR=$PWD/tmp
g=unit-root
mkdir -p "$g"
cp -a install-root/. "$g/"
p=$g/usr/libexec/marble-fingerprint
cp -a release/payload/. "$g/"
cp -a release/. "$g/v2pack/"
cp -a guest/mnt/marble-hal "$g/mnt/"
cp guest/usr/libexec/marble-fingerprint/OTA-SHA256SUMS "$p/"
cp guest/usr/libexec/marble-fingerprint/run-hal "$p/"
grep -q 'chroot "$root" /fixture serve' "$p/run-hal"
cp bin/gk-test "$g/gk-test"
u=$g/etc/systemd/system
mkdir -p "$u"
# Keep QEMU boot independent of graphical, telephony and USB gadget units.
for target in basic sysinit sockets; do
    printf '[Unit]\nDescription=QEMU %s\nDefaultDependencies=no\n' "$target" >"$u/$target.target"
done
cat >"$u/marble-hal-mounts.service" <<'UNIT'
[Unit]
Description=QEMU slot image views
DefaultDependencies=no
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh /fp-mounts
UNIT
cat >"$g/fp-mounts" <<'SH'
set -eu
mknod /dev/qseecom c 1 3
for part in system system_ext vendor firmware_mnt; do
    path=/mnt/marble-hal/$part
    mkdir -p "$path"
    mount --bind "$path" "$path"
    mount -o remount,bind,ro "$path"
done
SH
cat >"$u/fp-unit-test.service" <<'UNIT'
[Unit]
Description=Fingerprint unit checks
DefaultDependencies=no
[Service]
Type=oneshot
ExecStart=/bin/sh /fp-checks
StandardOutput=tty
StandardError=tty
TTYPath=/dev/console
UNIT
cat >"$g/fp-checks" <<'SH'
set -eu
finish() {
    systemctl --no-pager status marble-hal-mounts marble-fp-hal sailfish-fpd || :
    echo QEMU_SYSTEMD_END
    systemctl --force --force poweroff
}
trap finish 0
mkdir -p /run/dbus /run/systemd/boot-status
touch /run/systemd/boot-status/init-done
# The installer stage is complete; start only this manual test.
/bin/sh -n /v2pack/install-fingerprint-v2.sh
/bin/busybox ash /v2pack/install-fingerprint-v2.sh --dry-run
systemctl start marble-fp-hal
r=/run/marble-fingerprint
i=0
while [ ! -e "$r/backend-goodix" ] || [ ! -e "$r/gatekeeper-ready" ]; do
    sleep 1; i=$((i+1)); [ "$i" -lt 45 ]
done
test -f "$r/listeners-ready"
test -f "$r/ssd-device"
systemctl start sailfish-fpd
fpd=$(systemctl show -p MainPID --value sailfish-fpd)
test "$fpd" -gt 1
test "$(stat -Lc '%t:%T' "/proc/$fpd/root/dev/binder")" = "$(stat -Lc '%t:%T' "$r/binderfs/binder")"
grep -q '^system:x:1000:1000:' "/proc/$fpd/root/etc/passwd"
test "$(stat -Lc '%d:%i' "/proc/$fpd/root/var/lib/sailfish-fpd")" = "$(stat -Lc '%d:%i' /var/lib/marble-fingerprint/sailfish-fpd)"
i=0
while ! busctl --system call org.sailfishos.fingerprint1 /org/sailfishos/fingerprint1 org.sailfishos.fingerprint1 GetState | grep FPSTATE_INACTIVE; do
    sleep 1; i=$((i+1)); [ "$i" -lt 8 ]
done
systemctl stop marble-fp-hal
if systemctl is-active --quiet sailfish-fpd; then exit 1; fi
test ! -c "$r/binderfs/binder"
if dmsetup info marble-fingerprint-ssd >/dev/null 2>&1; then exit 1; fi
test -z "$(losetup -j /var/lib/marble-fingerprint/ssd-view/cow)"
echo QEMU_SSD_CLEANUP_PASS
echo QEMU_SYSTEMD_PASS
SH
# Direct ext4 boot. This test image contains the transport fixtures.
truncate -s 2300M tmp/unit.img
mkfs.ext4 -q -F -d "$g" tmp/unit.img
t=../marble-proper-v1/tools
LD_LIBRARY_PATH="$t/usr/lib/aarch64-linux-gnu" timeout 120 "$t/usr/bin/qemu-system-aarch64" \
    -L "$t/usr/share/qemu" -machine virt,accel=tcg -cpu cortex-a57 -smp 2 -m 900 \
    -nodefaults -display none -nic none -monitor none -serial stdio -no-reboot \
    -device qemu-xhci,id=xhci -drive file=tmp/unit.img,snapshot=on,if=none,format=raw,id=sf \
    -device usb-storage,bus=xhci.0,drive=sf \
    -drive file=tmp/ssd-origin.img,readonly=on,if=none,format=raw,id=ssd -device usb-storage,bus=xhci.0,drive=ssd \
    -kernel ../marble-core-pidns/arch/arm64/boot/Image \
    -append 'console=ttyAMA0 root=/dev/sda rootfstype=ext4 rootwait rw init=/usr/lib/systemd/systemd systemd.unit=fp-unit-test.service systemd.show_status=0 loglevel=4' >evidence/qemu-systemd.txt 2>&1
grep -q '^QEMU_SYSTEMD_PASS' evidence/qemu-systemd.txt
