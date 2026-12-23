#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 022

assets=/usr/share/marble-halium/sensors
registry_work=/run/marble-halium-sensor-registry
prepare=/run/marble-halium-sensors
bb=/marble-net/.watchdog/busybox
endpoint=android.hardware.sensors@2.0::ISensors/default
boot=$(cat /proc/sys/kernel/random/boot_id)

fail()
{
    printf 'marble_halium_sensors=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$(cat "$prepare/boot-id")" = "$boot" ] && [ -s /marble-net/sidecar-root ] ||
    fail hardware-not-prepared
read -r _ profile board < /marble-net/mainline-identity
[ "$profile:$board" = physical:marble ] || fail physical-board

android()
{
    "$bb" timeout -k 2 7 lxc-attach -n android --clear-env -- "$@" </dev/null
}

case "${1:-}" in
    registry)
        [ "$(findmnt -nr -o FSTYPE --target "$registry_work")" = tmpfs ] ||
            fail registry-runtime-filesystem
        root=$registry_work/root
        registry=$root/registry
        persist=$registry/sensors/persist
        mkdir -p "$root/bin" "$root/dev" "$persist"
        chmod 0755 "$root" "$root/bin"
        cp -p "$assets/registry-bin/"* "$root/bin/"
        cp -R "$assets/registry-seed/socinfo" "$registry/"
        cp -R "$assets/registry-seed/sensors/config" "$registry/sensors/"
        cp -p "$assets/registry-seed/sensors/sns_reg.conf" "$registry/sensors/"
        cp -R "$assets/registry-seed/sensors/registry/." "$persist/"
        [ -d "$persist/registry" ] || fail registry-seed
        chmod -R a+rX "$registry"
        chown -R 65534:65534 "$persist"
        chmod -R u+rwX "$persist"
        exec "$bb" unshare -m "$0" registry-exec
        ;;
    registry-exec)
        root=$registry_work/root
        mount --make-rprivate /
        mount -t tmpfs -o nosuid,dev,noexec,mode=0755,size=64k tmpfs "$root/dev"
        IFS=: read -r major minor < /sys/class/misc/fastrpc-sdsp/dev
        "$bb" mknod -m 0600 "$root/dev/fastrpc-sdsp" c "$major" "$minor"
        chown 65534:65534 "$root/dev/fastrpc-sdsp"
        exec "$assets/chroot-drop" "$root" /bin/ld-linux-aarch64.so.1 --library-path /bin \
            /bin/hexagonrpcd -f /dev/fastrpc-sdsp -d sdsp -s -R /registry \
            > "$registry_work/registry.log" 2>&1
        ;;
    wait-registry)
        for _ in $(seq 1 18); do
            if grep -Fxq marble_fastrpc=listener-initialized "$registry_work/registry.log" 2>/dev/null; then
                printf 'marble_halium_sensor_registry=ready|boot_id=%s\n' "$boot"
                exit 0
            fi
            sleep 1
        done
        fail registry-not-ready
        ;;
    hal)
        for id in system:1000 context_hub:1080 wakelock:3010; do
            [ "$(android /system/bin/id -g "${id%:*}")" = "${id#*:}" ] || fail vendor-groups
        done
        android /system/bin/test -x /dev/marble-sensor-qrtr || fail vendor-launcher
        android /system/bin/setprop sys.use_memfd true || fail android-memfd
        guest=$(lxc-info -n android -pH)
        case "$guest" in ''|*[!0-9]*) fail android-process ;; esac
        [ "$(readlink /proc/1/ns/user)" = "$(readlink "/proc/$guest/ns/user")" ] &&
            [ "$(readlink /proc/1/ns/net)" != "$(readlink "/proc/$guest/ns/net")" ] ||
            fail android-namespaces
        exec /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- /dev/marble-sensor-qrtr
        ;;
    wait-hal)
        for _ in $(seq 1 32); do
            if android /system/bin/lshal list -i 2>/dev/null | grep -Fxq "$endpoint"; then
                printf 'marble_halium_sensor_hal=ready|boot_id=%s|interface=%s\n' "$boot" "$endpoint"
                exit 0
            fi
            sleep 1
        done
        fail vendor-hal-not-ready
        ;;
    *) fail arguments ;;
esac
