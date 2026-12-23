#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

bb=/marble-net/.watchdog/busybox
stage=/run/marble-halium-bluetooth
assets=/usr/share/marble-halium/bluetooth
address_store=/var/lib/marble-halium/bluetooth
power=/dev/btpower
android_uart=/dev/ttyHS0
service=vendor.bluetooth-1-0-qti
endpoint=android.hardware.bluetooth@1.0::IBluetoothHci/default
tree=/sys/firmware/devicetree/base
serial=$tree/soc@0/geniqup@8c0000/serial@894000
boot=$(cat /proc/sys/kernel/random/boot_id)

fail()
{
    printf 'marble_halium_bluetooth_device=blocked|reason=%s\n' "$1" >&2
    exit 1
}

android()
{
    "$bb" timeout -k 2 6 lxc-attach -n android --clear-env -- "$@" </dev/null
}

expose()
{
    "$bb" timeout -k 2 8 lxc-device -n android "$1" "$2" "$2"
}

guest_mount()
{
    nsenter --target "$guest" --mount --root=/ --wd=/ -- "$bb" "$@"
}

local_address_valid()
{
    [ -f "$1" ] && [ ! -L "$1" ] && [ "$(stat -c %s "$1")" = 6 ] || return 1
    case "$(od -An -v -tx1 "$1" | tr -d '[:space:]')" in
        000000000000|ffffffffffff) return 1 ;;
    esac
}

cleanup()
{
    if [ "$(lxc-info -n android -pH 2>/dev/null)" = "$guest" ]; then
        if [ "$started" = 1 ]; then
            android /system/bin/setprop ctl.stop "$service" || return 1
            for _ in $(seq 1 9); do
                if [ "$(android /system/bin/getprop "init.svc.$service")" = stopped ]; then break; fi
                sleep 1
            done
            [ "$(android /system/bin/getprop "init.svc.$service")" = stopped ] || return 1
        fi
        if [ "$serial_added" = 1 ]; then
            if [ "$tty" != "$android_uart" ] && [ -c "$root$android_uart" ]; then
                mv -T "$root$android_uart" "$root$tty" || return 1
            fi
            if [ -c "$root$tty" ]; then expose del "$tty" || return 1; fi
        fi
        if [ "$power_added" = 1 ] && [ -c "$root$power" ]; then expose del "$power" || return 1; fi
        if [ "$mounted" = 1 ]; then guest_mount umount "$root/vendor/bt_firmware" || return 1; fi
    fi
    for name in $modules; do "$bb" rmmod "$name" || return 1; done
    rm -f -- "$stage/owner" "$stage/modules"
}

read -r _ profile board < /marble-net/mainline-identity
[ "$profile:$board" = physical:marble ] && [ -s /marble-net/sidecar-root ] &&
    [ "$(uname -r)" = 7.2.8 ] && [ -f "$serial/xiaomi,bt-uart-explicit-rts" ] &&
    [ "$(tr -d '\000' < "$serial/bluetooth/status")" = disabled ] ||
    fail physical-sidecar-required
[ "$(findmnt -nr -o FSTYPE --target "$stage")" = tmpfs ] || fail runtime-directory

case "${1:-}" in
    start)
        [ ! -e "$stage/owner" ] && [ ! -e "$power" ] && [ ! -d /sys/module/marble_btpower ] ||
            fail existing-state

        guest=$(lxc-info -n android -pH)
        case "$guest" in ''|*[!0-9]*) fail android-init ;; esac
        [ "$guest" -gt 1 ] && [ "$(android /system/bin/id -u bluetooth)" = 1002 ] &&
            [ "$(android /system/bin/id -g bluetooth)" = 1002 ] || fail android-account
        case "$(android /system/bin/getprop "init.svc.$service")" in
            ''|stopped) ;;
            *) fail existing-vendor-bluetooth ;;
        esac
        root=/proc/$guest/root
        tty=
        for node in /sys/class/tty/ttyHS*; do
            if [ "$(readlink -f "$node/device/of_node" 2>/dev/null)" = "$serial" ]; then
                [ -z "$tty" ] || fail ambiguous-uart
                tty=/dev/${node##*/}
            fi
        done
        [ -n "$tty" ] && [ -c "$tty" ] || fail uart-unavailable
        for target in "$root$tty" "$root$android_uart" "$root$power"; do
            [ ! -e "$target" ] && [ ! -L "$target" ] || fail existing-android-node
        done
        for name in bluetooth rfcomm bnep hci_vhci; do
            [ ! -d "/sys/module/$name" ] || fail existing-bluetooth-module
        done
        (cd "$assets"; sha256sum -c SHA256SUMS) || fail asset-checksum
        awk 'NR == FNR { imports[$1] = 1; next }
            $3 ~ /^__ksymtab_/ { sub(/^__ksymtab_/, "", $3); delete imports[$3] }
            END { for (name in imports) { print "Missing kernel export " name; bad = 1 } exit bad }' \
            "$assets/kernel-symbols" /proc/kallsyms || fail kernel-exports
        [ -d "$root/vendor/bt_firmware" ] && [ ! -L "$root/vendor/bt_firmware" ] &&
            ! grep -Fq ' /vendor/bt_firmware ' "/proc/$guest/mountinfo" || fail firmware-mountpoint
        firmware=$(readlink -f /dev/disk/by-partlabel/bluetooth_b)
        [ -b "$firmware" ] && grep -Fxq PARTNAME=bluetooth_b "/sys/class/block/${firmware##*/}/uevent" &&
            [ "$(blkid -p -s TYPE -o value "$firmware")" = vfat ] || fail firmware-device
        grep -Eq ' /data [^ ]+ .* - tmpfs ' "/proc/$guest/mountinfo" || fail android-data
        address_dir=$root/data/vendor/bluetooth
        [ -d "$root/data/vendor" ] && [ ! -L "$root/data/vendor" ] && [ ! -L "$address_dir" ] ||
            fail android-address-directory
        install -d -m 0770 -o 1002 -g 1002 "$address_dir"
        if [ -e "$address_store/btaddr_random.mac" ]; then
            local_address_valid "$address_store/btaddr_random.mac" || fail stored-address
            install -m 0644 -o 1002 -g 1002 "$address_store/btaddr_random.mac" "$address_dir/btaddr_random.mac"
        fi

        modules=
        started=0
        mounted=0
        serial_added=0
        power_added=0
        rollback()
        {
            ret=$?
            trap - EXIT HUP INT TERM
            cleanup || ret=1
            exit "$ret"
        }
        trap rollback EXIT
        trap 'exit 1' HUP INT TERM
        "$bb" insmod "$assets/marble-btpower.ko"
        modules=marble_btpower
        [ -c "$power" ] && [ "$(readlink -f /sys/class/misc/btpower/device/of_node)" = "$tree/marble-bluetooth-power" ] ||
            fail bluetooth-power-driver
        for name in ecc ecdh_generic bluetooth rfcomm bnep hci_vhci; do
            if [ -d "/sys/module/$name" ]; then continue; fi
            "$bb" insmod "$assets/$name.ko"
            modules="$name $modules"
        done
        [ -c /dev/vhci ] || fail hci-vhci
        guest_mount mount -t vfat -o ro,nosuid,nodev,noexec,uid=1002,gid=1002,fmask=0177,dmask=0077 \
            "$firmware" "$root/vendor/bt_firmware"
        mounted=1
        grep -Eq ' /vendor/bt_firmware ro,.* - vfat .* ro,' "/proc/$guest/mountinfo" || fail firmware-readback
        power_added=1
        expose add "$power"
        serial_added=1
        expose add "$tty"
        # LXC uses the same host and container path when determining the cgroup rule.
        if [ "$tty" != "$android_uart" ]; then mv -T "$root$tty" "$root$android_uart"; fi
        chown 1002:1002 "$root$power" "$root$android_uart"
        chmod 0600 "$root$power" "$root$android_uart"
        [ "$(stat -c '%t:%T' "$root$android_uart")" = "$(stat -c '%t:%T' "$tty")" ] || fail uart-readback
        started=1
        android /system/bin/setprop ctl.start "$service"
        for _ in $(seq 1 12); do
            if android /system/bin/lshal -i 2>/dev/null | grep -Fxq "$endpoint"; then break; fi
            sleep 1
        done
        android /system/bin/lshal -i 2>/dev/null | grep -Fxq "$endpoint" || fail bluetooth-hidl
        printf '%s %s %s\n' "$boot" "$guest" "$tty" > "$stage/owner"
        printf '%s\n' "$modules" > "$stage/modules"
        trap - EXIT HUP INT TERM
        printf 'marble_halium_bluetooth_device=ready|boot_id=%s|uart=%s|endpoint=%s\n' "$boot" "$tty" "$endpoint"
        ;;
    stop|ready)
        [ -r "$stage/owner" ] && [ -r "$stage/modules" ] || fail missing-lease
        read -r owner_boot guest tty < "$stage/owner"
        [ "$owner_boot" = "$boot" ] || fail boot-changed
        root=/proc/$guest/root
        if [ "$1" = stop ]; then
            modules=$(cat "$stage/modules")
            started=1
            mounted=1
            serial_added=1
            power_added=1
            cleanup || fail cleanup
            printf 'marble_halium_bluetooth_device=stopped|boot_id=%s\n' "$boot"
            exit 0
        fi
        binder=$(systemctl show -p MainPID --value marble-halium-bluebinder.service)
        case "$binder" in ''|0|*[!0-9]*) fail bluebinder-process ;; esac
        binder_ready()
        {
            journalctl -b -q --no-pager -o cat -u marble-halium-bluebinder.service "_PID=$binder" |
                grep -Fxq 'Bluetooth binder initialized successfully'
        }
        for _ in $(seq 1 18); do
            set -- /sys/devices/virtual/bluetooth/hci*
            if [ "$#" = 1 ] && [ -d "$1" ] && binder_ready; then break; fi
            sleep 1
        done
        [ "$#" = 1 ] && [ -d "$1" ] && binder_ready || fail virtual-controller
        [ "$(lxc-info -n android -pH)" = "$guest" ] || fail android-changed
        address=$root/data/vendor/bluetooth/btaddr_random.mac
        if [ -e "$address" ]; then
            local_address_valid "$address" && [ "$(stat -c '%u:%g' "$address")" = 1002:1002 ] ||
                fail android-address
            if [ -e "$address_store/btaddr_random.mac" ]; then
                cmp -s "$address" "$address_store/btaddr_random.mac" || fail address-changed
            else
                receipt=$(mktemp "$address_store/.address.XXXXXXXX")
                trap 'rm -f -- "$receipt"' EXIT
                install -m 0600 "$address" "$receipt"
                mv "$receipt" "$address_store/btaddr_random.mac"
            fi
        fi
        printf 'marble_halium_bluez_controller=ready|boot_id=%s|adapter=%s\n' "$boot" "${1##*/}"
        ;;
    *) fail arguments ;;
esac
