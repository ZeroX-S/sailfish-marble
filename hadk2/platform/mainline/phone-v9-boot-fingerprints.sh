#!/bin/sh
# Compare only the installed slot-B boot partitions, with UFS opened read-only.
set -eu
export LC_ALL=C

fail()
{
    printf 'marble_v9_boot_fingerprints=blocked|reason=%s\n' "$1"
    exit 1
}

[ "$#" -eq 2 ] || fail expected-mode-and-boot-id
mode=$1
boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$boot" = "$2" ] || fail boot-id
grep -Fxq ID=sailfishos /etc/sailfish-release || fail sailfish-release
[ "$(id -u)" = 0 ] || fail root-required

case "$mode" in
    installed-v9)
        grep -Fxq VERSION_ID=5.3.0.22 /etc/sailfish-release || fail installed-release
        grep -q 'androidboot.slot_suffix[[:space:]]*=[[:space:]]*"_b"' /proc/bootconfig ||
            fail installed-slot
        ;;
    mainline-ram)
        [ -f /marble-net/session-kept ] && [ -r /marble-net/mainline-identity ] ||
            fail development-session
        read -r run profile board < /marble-net/mainline-identity
        [ "$profile:$board" = physical:marble ] || fail ram-board
        [ "$(uname -r)" = 7.2.8 ] || fail ram-kernel
        read -r source filesystem <<ROOT
$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
ROOT
        case "$source:$filesystem" in
            *:tmpfs) ;;
            /dev/loop[0-9]*:ext4)
                [ -b "$source" ] && [ -f /run/marble-halium-dedicated-kernel ] &&
                    [ -s /marble-net/sidecar-root ] || fail sidecar-root
                read -r uuid < /marble-net/sidecar-root
                printf '%s\n' "$uuid" | grep -Eq '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$' ||
                    fail sidecar-identity
                [ "$(blkid -p -s UUID -o value "$source")" = "$uuid" ] &&
                    grep -Fxq "marble_halium_phone_stage=reading-storage|id=$run|boot_id=$boot|source=sidecar|uuid=$uuid|root=ext4" \
                        /marble-net/www/stage.log || fail sidecar-identity
                ;;
            *) fail ram-root ;;
        esac
        grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release || fail ram-release
        ;;
    *) fail unexpected-mode ;;
esac

partition_digest()
{
    if [ "$mode" = mainline-ram ] && [ -x /marble-net/.watchdog/busybox ]; then
        /marble-net/.watchdog/busybox timeout 25 sha256sum "$1"
    elif command -v timeout >/dev/null 2>&1; then
        timeout 25 sha256sum "$1"
    else
        sha256sum "$1"
    fi
}

for label in boot_b vendor_boot_b dtbo_b; do
    device=
    for uevent in /sys/class/block/*/uevent; do
        [ -r "$uevent" ] || continue
        grep -Fxq "PARTNAME=$label" "$uevent" || continue
        [ -z "$device" ] || fail "duplicate-partition-$label"
        block_dir=${uevent%/*}
        device=/dev/${block_dir##*/}
    done
    [ -b "$device" ] || fail "missing-partition-$label"
    result=$(partition_digest "$device") || fail "read-$label"
    printf '%s  /dev/disk/by-partlabel/%s\n' "${result%% *}" "$label"
done
printf 'marble_v9_boot_fingerprints=ready|mode=%s|boot_id=%s|slot=b|partitions=3\n' "$mode" "$boot"
