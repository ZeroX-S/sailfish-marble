#!/bin/sh
# Attach Marble's verified sensor hardware to the private Android container.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 022

work=/run/marble-halium-sensors
assets=/usr/share/marble-halium/sensors
host_node=/dev/fastrpc-sdsp
guest_node=dev/sdsprpc-smd
lxc_config=/usr/share/marble-halium/android.conf
stock_rc=/vendor/etc/init/vendor.sensors.sscrpcd.rc
bb=/marble-net/.watchdog/busybox

fail()
{
    printf 'marble_halium_sensor_prepare=blocked|reason=%s\n' "$1" >&2
    exit 1
}

if [ "${1:-}" = stop ]; then
    if mountpoint -q "$work/dev"; then umount "$work/dev"; fi
    exit 0
fi
[ "$#" = 0 ] || fail arguments
[ "$(id -u):$(uname -r)" = 0:7.2.8 ] && [ -f /run/marble-halium-dedicated-kernel ] &&
    [ -s /marble-net/sidecar-root ] && [ ! -e /marble-net/sidecar-storage ] || fail private-root
read -r run profile board < /marble-net/mainline-identity
[ "$profile:$board" = physical:marble ] || fail physical-board
boot=$(cat /proc/sys/kernel/random/boot_id)
root=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
case "$root" in /dev/loop[0-9]*' ext4') ;; *) fail private-root ;; esac
[ "$(findmnt -nr -o FSTYPE --target "$work")" = tmpfs ] &&
    [ "$(findmnt -nr -o SOURCE,FSTYPE --target "$assets")" = "$root" ] &&
    [ "$(findmnt -nr -o SOURCE,FSTYPE --target /lib/firmware)" = "$root" ] || fail filesystems
(cd "$assets"; sha256sum -c SHA256SUMS >/dev/null) || fail asset-checksum
(cd /lib/firmware; sha256sum -c "$assets/firmware.sha256" >/dev/null) || fail firmware-checksum
[ "$(lxc-info -n android -sH)" = STOPPED ] || fail existing-container
config=/run/marble-hwc2-prepare/android.conf
[ -f "$config" ] && [ -f /run/marble-hwc2-prepare/boot-id ] &&
    [ "$(cat /run/marble-hwc2-prepare/boot-id)" = "$boot" ] &&
    [ "$(stat -c '%d:%i' "$lxc_config")" = "$(stat -c '%d:%i' "$config")" ] || fail graphics-prepare

if [ ! -d /sys/module/fastrpc ]; then
    "$bb" timeout -k 2 10 "$bb" insmod "$assets/fastrpc.ko" || fail fastrpc-module
fi
set -- /sys/bus/platform/devices/2400000.remoteproc/remoteproc/remoteproc*
[ "$#" = 1 ] && [ "$(cat "$1/name")" = slpi ] &&
    [ "$(cat "$1/firmware")" = qcom/sm8475/xiaomi/marble/slpi2.mdt ] || fail slpi-identity
slpi=$1
case "$(cat "$slpi/state")" in
    running)
        ! pgrep -x hexagonrpcd >/dev/null || fail sdsp-in-use
        # shellcheck disable=SC2016
        "$bb" timeout -k 2 12 sh -c 'printf "%s\n" stop > "$1/state"' slpi "$slpi" || fail slpi-stop
        ;;
    offline) ;;
    *) fail slpi-state ;;
esac
[ "$(cat "$slpi/state")" = offline ] || fail slpi-not-offline
# shellcheck disable=SC2016
"$bb" timeout -k 2 12 sh -c 'printf "%s\n" start > "$1/state"' slpi "$slpi" || fail slpi-start
for _ in $(seq 1 16); do
    if [ "$(cat "$slpi/state")" = running ] && [ -c "$host_node" ]; then break; fi
    sleep 1
done
[ "$(cat "$slpi/state")" = running ] && [ -c "$host_node" ] && [ ! -L "$host_node" ] || fail sdsp-link
number=$(stat -Lc '%t:%T' "$host_node")
major=$(printf '%d' "0x${number%:*}")
minor=$(printf '%d' "0x${number#*:}")
[ "$(cat /sys/class/misc/fastrpc-sdsp/dev)" = "$major:$minor" ] || fail sdsp-device

[ ! -e "$work/fragment" ] || fail existing-fragment
mkdir "$work/dev"
mount -t tmpfs -o mode=0755,size=64k,dev,nosuid,noexec tmpfs "$work/dev" || fail sdsp-tmpfs
awk '
    $0 == "service vendor.sensors /vendor/bin/sscrpcd sensorspd" {
        print
        print "    disabled"
        count++
        next
    }
    {print}
    END {exit !(count == 1)}
' "$stock_rc" > "$work/sscrpcd.rc" || fail stock-registry-service
"$bb" mknod -m 0660 "$work/dev/sdsp" c "$major" "$minor"
chown 1000:1000 "$work/dev/sdsp"
{
    printf 'lxc.cgroup.devices.allow = c %s:%s rw\n' "$major" "$minor"
    printf 'lxc.cgroup2.devices.allow = c %s:%s rw\n' "$major" "$minor"
    printf 'lxc.mount.entry = %s/dev/sdsp %s none bind,create=file 0 0\n' "$work" "$guest_node"
    printf 'lxc.mount.entry = %s/run-sensor-with-qrtr dev/marble-sensor-qrtr none bind,ro,create=file 0 0\n' "$assets"
    printf 'lxc.mount.entry = %s/sscrpcd.rc %s none bind,ro 0 0\n' "$work" "${stock_rc#/}"
} > "$work/fragment"
cat "$work/fragment" >> "$config"
printf '%s\n' "$boot" > "$work/boot-id"
printf 'marble_halium_sensor_prepare=ready|run=%s|boot_id=%s\n' "$run" "$boot"
