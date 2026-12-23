#!/bin/sh
# Measure compressed volume size or explicitly stream a read-only backup.
set -eu
set -o pipefail
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077

fail()
{
    printf 'marble_userdata_backup_measurement=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$#" -ge 2 ] || fail boot-id-and-mode-required
boot=$1
mode=$2
case "$boot" in ''|*[!0-9a-f-]*) fail invalid-boot-id ;; esac
[ "${#boot}" -eq 36 ] || fail invalid-boot-id
case "$mode:$#" in sample:2|count:3|stream:3) ;; *) fail unexpected-mode-or-arguments ;; esac
[ "$(id -u):$(uname -r)" = 0:7.2.8 ] || fail unexpected-system
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] || fail boot-identity
read -r run profile board < /marble-net/mainline-identity
case "$run" in ''|*[!0-9a-f]*) fail ram-identity ;; esac
[ "${#run}" -eq 16 ] && [ "$profile:$board" = physical:marble ] || fail ram-identity
[ "$(cat /marble-net/sidecar-storage)" = ram-copy ] || fail sidecar-storage
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ] || fail runtime-fs

read -r disk < /marble-net/sidecar-userdata
case "$disk" in ''|*[!a-zA-Z0-9_-]*) fail invalid-block-name ;; esac
device=/dev/$disk
[ -b "$device" ] && [ "$(readlink -f /dev/disk/by-partlabel/userdata)" = "$device" ] || fail userdata-device
[ "$(blockdev --getro "$device")" = 1 ] && [ ! -d "/sys/fs/ext4/$disk" ] || fail userdata-must-be-unmounted-read-only
devnum=$(cat "/sys/class/block/$disk/dev")
if findmnt -nr -o MAJ:MIN | grep -Fx "$devnum" >/dev/null; then fail userdata-mounted; fi
for holder in "/sys/class/block/$disk/holders/"*; do
    [ ! -e "$holder" ] || fail userdata-has-holders
done

bytes=$(blockdev --getsize64 "$device")
case "$bytes" in ''|0|*[!0-9]*) fail userdata-size ;; esac
work=$(mktemp -d /run/marble-backup-size.XXXXXXXX)
hasher=
cleanup()
{
    if [ -n "$hasher" ]; then
        kill "$hasher" 2>/dev/null || :
        wait "$hasher" 2>/dev/null || :
    fi
    rm -f "$work/dd.log" "$work/raw-input" "$work/raw.sha256"
    rmdir "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
chunk=$((16 * 1024 * 1024))

if [ "$mode" != sample ]; then
    counter=$3
    [ -f "$counter" ] && [ ! -L "$counter" ] && [ -x "$counter" ] || fail counter-file
    [ "$(stat -c '%u:%a' "$counter")" = 0:700 ] || fail counter-ownership
    [ "$(findmnt -nr -o FSTYPE --target "$counter")" = tmpfs ] || fail counter-fs
fi

if [ "$mode" = stream ]; then
    [ ! -t 1 ] || fail binary-stream-needs-a-file-or-pipe
    mkfifo "$work/raw-input"
    sha256sum < "$work/raw-input" > "$work/raw.sha256" &
    hasher=$!
    if ! dd if="$device" bs="$chunk" iflag=fullblock 2> "$work/dd.log" |
        tee "$work/raw-input" | "$counter" --emit; then
        fail stream-read-or-compression
    fi
    wait "$hasher" || fail source-hash
    hasher=
    raw_hash=$(awk '{print $1}' "$work/raw.sha256")
    printf '%s\n' "$raw_hash" | grep -Eq '^[0-9a-f]{64}$' || fail source-hash
    printf 'marble_userdata_backup_source=ready|boot_id=%s|codec=zstd-level1|bytes=%s|sha256=%s\n' \
        "$boot" "$bytes" "$raw_hash" >&2
    exit 0
fi

if [ "$mode" = count ]; then
    printf 'marble_userdata_backup_measurement=started|boot_id=%s|codec=zstd-level1|bytes=%s\n' "$boot" "$bytes"
    if ! result=$(dd if="$device" bs="$chunk" iflag=fullblock 2> "$work/dd.log" | "$counter"); then
        fail stream-read-or-compression
    fi
    read_bytes=$(printf '%s\n' "$result" | sed -n 's/^marble_zstd_count=ready|version=[0-9.]*|read_bytes=\([0-9]*\)|compressed_bytes=[0-9]*$/\1/p')
    [ "$read_bytes" = "$bytes" ] || fail short-read
    printf '%s\n' "$result"
    printf 'marble_userdata_backup_measurement=ready|mode=count|boot_id=%s|codec=zstd-level1|bytes=%s|compressed_bytes=%s\n' \
        "$boot" "$bytes" "${result##*|compressed_bytes=}"
    exit 0
fi

if command -v zstd >/dev/null; then
    codec=zstd-level1
else
    command -v gzip >/dev/null || fail compressor-unavailable
    codec=gzip-level1
fi
compress()
{
    case "$codec" in
        zstd-level1) zstd -q -1 -T2 -c ;;
        gzip-level1) gzip -1 -n -c ;;
    esac
}

chunks=$((bytes / chunk))
samples=128
[ "$chunks" -ge "$samples" ] || fail insufficient-blocks
seed=4219
sum=0
projected=$((bytes % chunk))
index=0
while [ "$index" -lt "$samples" ]; do
    start=$((index * chunks / samples))
    stop=$(((index + 1) * chunks / samples))
    seed=$(((seed * 1664525 + 1013904223) % 4294967296))
    selected=$((start + seed % (stop - start)))
    if ! packed=$(dd if="$device" bs="$chunk" skip="$selected" count=1 iflag=fullblock 2> "$work/dd.log" |
        compress | wc -c); then
        fail sample-read-or-compression
    fi
    grep -Fxq '1+0 records out' "$work/dd.log" || fail short-sample
    sum=$((sum + packed))
    projected=$((projected + packed * (stop - start)))
    printf 'marble_userdata_backup_sample|index=%s|stratum_blocks=%s|compressed_bytes=%s\n' \
        "$index" "$((stop - start))" "$((packed))"
    index=$((index + 1))
done
printf 'marble_userdata_backup_measurement=ready|mode=sample|boot_id=%s|codec=%s|bytes=%s|sample_bytes=%s|compressed_sample_bytes=%s|projected_bytes=%s\n' \
    "$boot" "$codec" "$bytes" "$((samples * chunk))" "$sum" "$projected"
