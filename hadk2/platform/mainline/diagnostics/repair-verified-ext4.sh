#!/bin/sh
# Run noninteractive repair on an identified offline ext4 volume.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin

fail()
{
    printf 'marble_ext4_repair=blocked|reason=%s\n' "$1" >&2
    exit 1
}

mode=${1:-}
case "$mode" in
    --direct|--direct-orphan-metadata)
        shift
        [ "$#" = 2 ] || fail device-and-size-required
        ;;
    *)
        mode=verified-backup
        [ "$#" = 3 ] || fail device-size-and-raw-sha256-required
        ;;
esac
device=$1
bytes=$2
sha=${3:-}
case "$device" in /dev/*) ;; *) fail device-path ;; esac
disk=${device##*/}
case "$disk" in ''|*[!a-zA-Z0-9_-]*) fail device-path ;; esac
case "$bytes" in ''|0|*[!0-9]*) fail backup-size ;; esac
if [ "$mode" = verified-backup ]; then
    case "$sha" in ''|*[!a-f0-9]*) fail backup-digest ;; esac
    [ "${#sha}" = 64 ] || fail backup-digest
fi
[ "$(id -u)" = 0 ] && [ -b "$device" ] && [ "$(readlink -f "$device")" = "$device" ] || fail block-device
[ "$(blockdev --getsize64 "$device")" = "$bytes" ] || fail backup-size
[ "$(blkid -p -s TYPE -o value "$device")" = ext4 ] || fail filesystem-type

offline_readonly()
{
    [ "$(blockdev --getro "$device")" = 1 ] && [ ! -d "/sys/fs/ext4/$disk" ] || return 1
    devnum=$(cat "/sys/class/block/$disk/dev") || return 1
    mounted=$(findmnt -nr -o MAJ:MIN) || return 1
    if printf '%s\n' "$mounted" | grep -Fxq "$devnum"; then return 1; fi
    for holder in "/sys/class/block/$disk/holders/"*; do
        [ ! -e "$holder" ] || return 1
    done
}

may_write=no
config=
cleanup()
{
    status=$?
    trap - EXIT
    if [ "$may_write" = yes ]; then
        sync
        blockdev --setro "$device" || fail restore-readonly
    fi
    if [ -n "$config" ]; then rm -f -- "$config"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

offline_readonly || fail volume-not-offline-readonly
if [ "$mode" != verified-backup ]; then
    printf 'marble_ext4_repair=source-identified|device=%s|bytes=%s|mode=direct-unmounted-read-only\n' "$device" "$bytes"
else
    printf 'marble_ext4_repair=checking-source|device=%s|bytes=%s\n' "$device" "$bytes"
    actual=$(sha256sum "$device") || fail source-read
    [ "${actual%% *}" = "$sha" ] || fail source-not-matching-backup
    printf '%s\n' 'marble_ext4_repair=source-matched|mode=unmounted-read-only'
fi

before=0
e2fsck -fn "$device" </dev/null || before=$?
case "$before" in 0|4) ;; *) fail "offline-check-exit-$before" ;; esac
offline_readonly || fail volume-not-offline-readonly
repaired=0
if [ "$before" = 4 ]; then
    if [ "$mode" = --direct-orphan-metadata ]; then
        [ ! -e /etc/e2fsck.conf ] || fail unexpected-system-e2fsck-config
        config=$(mktemp /run/marble-e2fsck-orphan.XXXXXXXX)
        # e2fsprogs 1.47.2: PR_1_LOW_DTIME and its orphan-list latch.
        cat > "$config" <<'E2FSCK'
[problems]
    0x010036 = {
        preen_ok = true
    }
    0x010037 = {
        preen_ok = true
    }
E2FSCK
        printf '%s\n' 'marble_ext4_repair_policy=ready|extra_preen=orphan-dtime-only'
    fi
    printf '%s\n' 'marble_ext4_repair=running|mode=automatic-offline-preen'
    may_write=yes
    blockdev --setrw "$device" || fail enable-writes
    [ "$(blockdev --getro "$device")" = 0 ] || fail enable-writes
    if [ -n "$config" ]; then
        E2FSCK_CONFIG="$config" e2fsck -fp "$device" </dev/null || repaired=$?
    else
        e2fsck -fp "$device" </dev/null || repaired=$?
    fi
    sync
    blockdev --setro "$device" || fail restore-readonly
    may_write=no
    case "$repaired" in 0|1|2|3) ;; *) fail "automatic-repair-exit-$repaired" ;; esac
    offline_readonly || fail volume-not-offline-readonly
    e2fsck -fn "$device" </dev/null || fail offline-postcheck
fi
offline_readonly || fail volume-not-offline-readonly
header=$(tune2fs -l "$device") || fail superblock-readback
printf '%s\n' "$header" | grep -Eq '^Filesystem state:[[:blank:]]+clean$' || fail superblock-not-clean
printf 'marble_ext4_repair=ready|device=%s|precheck=%s|preen=%s|postcheck=clean|device_state=unmounted-read-only\n' \
    "$device" "$before" "$repaired"
