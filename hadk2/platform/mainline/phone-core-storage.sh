#!/bin/sh
# Verify the UFS userdata filesystem from the mainline RAM boot.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_core_storage=blocked|reason=%s\n' "$1" >&2
    exit 1
}

case "$#:${2:-}" in
    1:) write_marker=no ;;
    2:--write-staged-marker) write_marker=yes ;;
    *) fail expected-boot-id-and-optional-write-staged-marker ;;
esac
boot=$1
[ "$(id -u):$(uname -r)" = 0:7.2.8 ] || fail kernel-or-uid
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] || fail boot-identity
read -r run profile board < /marble-net/mainline-identity || fail missing-ram-identity
[ "$profile:$board" = physical:marble ] && [ -f /marble-net/session-kept ] || fail ram-identity
[ "$(findmnt -nr -o FSTYPE --target /)" = tmpfs ] || fail root-not-ram
if [ "$write_marker" = yes ]; then
    case "$run" in ''|*[!a-f0-9]*) fail invalid-run-id ;; esac
    [ "${#run}" -eq 16 ] || fail invalid-run-id
    grep -Fq "marble_halium_phone_stage=reading-storage|id=$run|boot_id=$boot|source=userdata|" \
        /marble-net/www/stage.log || fail expected-boot-from-staged-userland
fi

entry=
for file in /sys/class/block/*/uevent; do
    [ -r "$file" ] && grep -Fxq PARTNAME=userdata "$file" || continue
    [ -z "$entry" ] || fail duplicate-userdata
    entry=${file%/uevent}
done
[ -n "$entry" ] || fail missing-userdata
device=/dev/${entry##*/}
[ -b "$device" ] || fail missing-userdata-block
major_minor=$(cat "$entry/dev")
[ -n "$major_minor" ] || fail no-device-number
if findmnt -rn -o MAJ:MIN | grep -Fxq "$major_minor"; then
    fail userdata-already-mounted
fi
[ -d "$entry/holders" ] || fail missing-userdata-holders
set -- "$entry/holders/"*
[ ! -e "$1" ] || fail userdata-has-holders

view=$(mktemp -d /run/marble-userdata-ro.XXXXXX)
scratch=
cleanup()
{
    result=$?
    trap - EXIT
    if [ -n "$scratch" ]; then
        rm -f -- "$scratch/payload" || result=1
        rmdir -- "$scratch" || result=1
    fi
    if mountpoint -q "$view"; then
        umount "$view" || result=1
    fi
    rmdir "$view" || result=1
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

mount -t ext4 -o ro,noload,nodev,nosuid,noexec "$device" "$view" || fail userdata-read-only-mount
[ "$(findmnt -nr -o MAJ:MIN --mountpoint "$view")" = "$major_minor" ] || fail unexpected-mount-device
findmnt -nr -o OPTIONS --mountpoint "$view" | grep -Eq '(^|,)ro(,|$)' || fail userdata-not-read-only
grep -Fxq ID=sailfishos "$view/etc/sailfish-release" &&
    grep -Fxq VERSION_ID=5.3.0.22 "$view/etc/sailfish-release" || fail unexpected-v9-root
free_kib=$(df -Pk "$view" | awk 'NR==2 { print $4 }')
case "$free_kib" in ''|*[!0-9]*) fail missing-free-space ;; esac
umount "$view" || fail userdata-unmount
printf 'marble_core_storage=ready|scope=physical-userdata-read|fs=ext4|v9=5.3.0.22|free_kib=%s|boot_id=%s\n' \
    "$free_kib" "$boot"

if [ "$write_marker" = yes ]; then
    mount -t ext4 -o rw,noatime,nodev,nosuid,noexec "$device" "$view" || fail userdata-marker-mount
    [ "$(findmnt -nr -o MAJ:MIN --mountpoint "$view")" = "$major_minor" ] || fail unexpected-mount-device
    base=$view/var/lib/marble-halium-stage/5.3.0.26
    [ "$(readlink -f "$base")" = "$base" ] && [ "$(stat -c '%u:%a' "$base")" = 0:700 ] ||
        fail unexpected-stage-directory
    state=$base/probe-state
    [ ! -L "$state" ] || fail linked-state-directory
    if [ ! -d "$state" ]; then mkdir -m 0700 "$state" || fail create-state-directory; fi
    [ "$(readlink -f "$state")" = "$state" ] && [ "$(stat -c '%u:%a' "$state")" = 0:700 ] ||
        fail unexpected-state-directory
    marker=$state/$run.txt
    payload="marble_staged_state|run=$run|boot_id=$boot"
    if [ ! -e "$marker" ] && [ ! -L "$marker" ]; then
        scratch=$(mktemp -d "$state/.marker.XXXXXX")
        printf '%s\n' "$payload" > "$scratch/payload"
        ln "$scratch/payload" "$marker" || fail publish-marker
        rm -- "$scratch/payload"
        rmdir -- "$scratch"
        scratch=
    fi
    [ -f "$marker" ] && [ ! -L "$marker" ] && [ "$(cat "$marker")" = "$payload" ] || fail marker-readback
    sync
    umount "$view" || fail release-writable-userdata
    mount -t ext4 -o ro,noload,nodev,nosuid,noexec "$device" "$view" || fail marker-remount
    [ "$(cat "$marker")" = "$payload" ] || fail marker-remount-readback
    checksum=$(sha256sum "$marker")
    printf 'marble_core_storage_marker=ready|fs=ext4|run=%s|sha256=%s|readback=remount\n' "$run" "${checksum%% *}"
fi
