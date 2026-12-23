#!/android/marble-initrd/busybox sh
set -eu

support=/android/marble-initrd
bb() { "$support/busybox" "$@"; }

IFS= read -r run_id < "$support/usb-probe-id"

if [ "${1:-}" = report ]; then
    . /etc/sailfish-release
    IFS= read -r init < /proc/1/comm
    IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
    [ "$ID:$init" = sailfishos:systemd ]
    bb grep -q ' /sys/fs/cgroup .* - cgroup2 ' /proc/1/mountinfo
    printf '<5>marble_halium_phone_bootstrap=systemd-ready|id=%s|cgroup=v2\n' "$run_id" >/dev/kmsg
    if [ -f /marble-net/transport-ready ]; then
        printf 'marble_native_ecm=ready|id=%s|pid1=systemd|boot_id=%s|release=%s\n' \
            "$run_id" "$boot_id" "$VERSION_ID" > /marble-net/status
        bb mv /marble-net/status /marble-net/www/status
    fi
    exit 0
fi

[ -c /dev/null ] || bb mknod -m 666 /dev/null c 1 3
bb mkdir /marble-net
bb mount -t tmpfs -o mode=0755,nosuid,nodev,size=16m tmpfs /marble-net
bb mkdir /marble-net/.watchdog
bb cp "$support/busybox" /marble-net/.watchdog/busybox
watchdog=90
if [ -f "$support/stage.meta" ]; then watchdog=420; fi
if [ -x "$support/debug/dropbearmulti" ]; then watchdog=1800; fi
# Keep the watchdog's executable and working directory alive across switch_root.
(cd /marble-net/.watchdog; ./busybox sleep "$watchdog"; ./busybox reboot -nf) </dev/null >/dev/null 2>&1 &

bb mount -t proc proc /proc
bb mount -t sysfs sysfs /sys
bb mount -t devtmpfs devtmpfs /dev

kernel=$(bb uname -r)
[ "$kernel" = 5.10.245-gki-g992742f9cdcc ]
printf '<5>marble_halium_phone_bootstrap=starting|id=%s|kernel=%s\n' "$run_id" "$kernel" >/dev/kmsg
# Generic QEMU cannot expose this controller. Keep the independent PID 1
# witness usable there while requiring the USB status file on the phone.
if bb sh "$support/usb-witness" netkeep; then
    bb touch /marble-net/transport-ready
    printf '<5>marble_halium_phone_bootstrap=usb-ready|id=%s\n' "$run_id" >/dev/kmsg
    if [ -f "$support/stage.meta" ]; then exec "$support/busybox" sh "$support/stage"; fi
else
    status=$?
    bb rm -f /marble-net/www/status
    printf '<4>marble_halium_phone_bootstrap=usb-unavailable|id=%s|status=%s\n' "$run_id" "$status" >/dev/kmsg
fi
exec /usr/lib/systemd/systemd
