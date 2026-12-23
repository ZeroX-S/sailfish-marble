#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

device=/dev/nq-nci
module=marble_nci
assets=/usr/share/marble-halium/nfc
stage=/run/marble-halium-nfc
tree=/proc/device-tree/soc@0/geniqup@ac0000/i2c@a84000/nfc@28
bb=/marble-net/.watchdog/busybox
boot=$(cat /proc/sys/kernel/random/boot_id)

fail()
{
    printf 'marble_halium_nfc_device=blocked|reason=%s\n' "$1" >&2
    exit 1
}

android()
{
    "$bb" timeout -k 2 6 lxc-attach -n android --clear-env -- "$@" </dev/null
}

expose()
{
    "$bb" timeout -k 2 8 lxc-device -n android "$1" "$device" "$device"
}

current_guest()
{
    guest=$(lxc-info -n android -pH)
    case "$guest" in ''|*[!0-9]*) return 1 ;; esac
    [ "$guest" -gt 1 ] && [ -d "/proc/$guest/root/dev" ]
}

read -r _ profile board < /marble-net/mainline-identity
[ "$profile:$board" = physical:marble ] && [ -s /marble-net/sidecar-root ] &&
    [ "$(uname -r)" = 7.2.8 ] && [ -f "$tree/compatible" ] &&
    [ "$(tr -d '\000' < "$tree/compatible")" = xiaomi,marble-nci-halium ] ||
    fail physical-sidecar-required

case "${1:-}" in
    start)
        [ ! -e "$device" ] && [ ! -d "/sys/module/$module" ] || fail device-already-present
        [ "$(findmnt -nr -o FSTYPE --target "$stage")" = tmpfs ] || fail runtime-filesystem
        current_guest || fail android-init
        target=/proc/$guest/root$device
        [ ! -e "$target" ] && [ ! -L "$target" ] || fail android-device-already-present
        [ "$(android /system/bin/id -u nfc)" = 1027 ] &&
            [ "$(android /system/bin/id -g nfc)" = 1027 ] || fail android-nfc-account
        (
            cd "$assets"
            sha256sum -c SHA256SUMS
        ) || fail asset-checksum
        awk 'NR == FNR { imports[$1] = 1; next }
            $3 ~ /^__ksymtab_/ { sub(/^__ksymtab_/, "", $3); delete imports[$3] }
            END { for (name in imports) { print "Missing kernel export " name; bad = 1 } exit bad }' \
            "$assets/imports" /proc/kallsyms || fail kernel-exports

        loaded=0
        added=0
        rollback()
        {
            ret=$?
            trap - EXIT HUP INT TERM
            if [ "$added" = 1 ] && [ -c "$target" ]; then expose del || ret=1; fi
            if [ "$loaded" = 1 ]; then "$bb" rmmod "$module" || ret=1; fi
            exit "$ret"
        }
        trap rollback EXIT
        trap 'exit 1' HUP INT TERM
        "$bb" insmod "$assets/marble-nci.ko" || fail module-load
        loaded=1
        [ -c "$device" ] &&
            [ "$(readlink -f /sys/class/misc/nq-nci/device/of_node)" = "$(readlink -f "$tree")" ] ||
            fail controller-not-bound
        numbers=$(stat -c '%t:%T' "$device")
        added=1
        expose add || fail device-add
        chown 1027:1027 "$target"
        chmod 0600 "$target"
        [ "$(stat -c '%t:%T %u:%g:%a' "$target")" = "$numbers 1027:1027:600" ] ||
            fail device-readback
        printf '%s %s\n' "$boot" "$guest" > "$stage/owner"
        trap - EXIT HUP INT TERM
        printf 'marble_halium_nfc_device=ready|boot_id=%s|android_pid=%s|device=%s\n' "$boot" "$guest" "$numbers"
        ;;
    stop)
        [ -r "$stage/owner" ] || exit 0
        read -r owner_boot owner_guest < "$stage/owner"
        [ "$owner_boot" = "$boot" ] || fail boot-changed
        if current_guest && [ "$guest" = "$owner_guest" ] && [ -c "/proc/$guest/root$device" ]; then
            expose del || fail device-remove
            [ ! -e "/proc/$guest/root$device" ] || fail device-still-exposed
        fi
        "$bb" rmmod "$module" || fail module-unload
        [ ! -e "$device" ] || fail host-device-still-present
        rm -f -- "$stage/owner"
        printf 'marble_halium_nfc_device=stopped|boot_id=%s\n' "$boot"
        ;;
    *) fail arguments ;;
esac
