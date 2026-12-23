#!/bin/bash
export COPYFILE_DISABLE=1
# Extract the signed firmware files from a read-only Marble modem partition.
set -euo pipefail

if (( $# != 3 && $# != 4 )); then
    printf 'Usage: %s TRIAL_OUTPUT SSH_IDENTITY NEW_FIRMWARE_DIRECTORY [a|b]\n' "$0" >&2
    exit 2
fi
session=$1
identity=$2
output=$3
slot=${4:-b}
[[ $slot = a || $slot = b ]]
boot=$(sed -n 's/.*|boot_id=\([^|]*\)|.*/\1/p' "$session/boot/status.log")
[[ $boot =~ ^[a-f0-9-]{36}$ && ! -e $output && ! -L $output ]]
grep -Fq "marble_halium_development_probe=ready|id=7b02612010000053|boot_id=$boot|" "$session/boot-launch.log"
stage=$(mktemp -d "$(dirname -- "$output")/.marble-firmware.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT

ssh -T -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes \
    -o "UserKnownHostsFile=$session/boot/known_hosts" -o ConnectTimeout=4 \
    -o ServerAliveInterval=4 -o ServerAliveCountMax=3 -i "$identity" \
    -p 2222 root@192.168.231.1 sh -s -- "$boot" "$slot" <<'PHONE' | tar -xf - -C "$stage"
set -eu
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$1" ]
[ "$(cat /marble-net/mainline-identity)" = '7b02612010000053 physical marble' ]
case "$2" in a|b) ;; *) exit 2 ;; esac
device=/dev/disk/by-partlabel/modem_$2
[ -b "$device" ] && [ "$(blkid -p -s TYPE -o value "$device")" = vfat ]
grep -q 'vfat' /proc/filesystems || modprobe vfat
exec /usr/bin/unshare --mount --propagation private /bin/sh -eu -c '
    [ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
    [ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ]
    work=$(mktemp -d /run/marble-v9-firmware.XXXXXXXX)
    mkdir "$work/input" "$work/output" "$work/output/firmware"
    cleanup() {
        rc=$?
        trap - EXIT
        if mountpoint -q "$work/input"; then umount "$work/input" || rc=1; fi
        rm -rf -- "$work"
        exit "$rc"
    }
    trap cleanup EXIT
    mount -t vfat -o ro,nodev,nosuid,noexec "$1" "$work/input"
    findmnt -nr -o OPTIONS --mountpoint "$work/input" | grep -Eq "^ro(,|$)"
    image="$work/input/image"
    [ -f "$image/modem.mdt" ] && [ -f "$image/ipa_fws.mdt" ] && [ -f "$image/modemr.jsn" ]
    for part in modem ipa_fws; do
        count=0
        for file in "$image/$part".b[0-9][0-9]; do
            [ -f "$file" ] && [ ! -L "$file" ]
            cp "$file" "$work/output/firmware"
            count=$((count + 1))
        done
        [ "$count" -gt 0 ]
        cp "$image/$part.mdt" "$work/output/firmware"
    done
    cp "$image/modemr.jsn" "$work/output/firmware"
    profiles=
    for path in "$image/modem_pr" "$work/input/modem_pr"; do
        [ -d "$path" ] || continue
        [ -z "$profiles" ]
        profiles=$path
    done
    [ -n "$profiles" ] && [ ! -L "$profiles" ]
    [ -z "$(find "$profiles" -xdev ! -type f ! -type d -print -quit)" ]
    cp -R "$profiles" "$work/output/firmware/modem_pr"
    cd "$work/output"
    find firmware -type f | LC_ALL=C sort | while IFS= read -r entry; do
        sha256sum "$entry"
    done > SHA256SUMS
    printf "source=installed-modem_%s-vfat-readonly\\nboot_id=%s\\n" "$3" "$2" > SOURCE
    tar --exclude='._*' --exclude='.DS_Store' -cf - firmware SHA256SUMS SOURCE
' sh "$device" "$1" "$2"
PHONE

(cd "$stage"; shasum -a 256 -c SHA256SUMS >/dev/null)
[[ ! -e $output && ! -L $output ]]
mv "$stage" "$output"
printf 'marble_stock_modem_firmware=ready|files=%s|boot_id=%s|partition=modem_%s\n' \
    "$(awk 'END {print NR}' "$output/SHA256SUMS")" "$boot" "$slot"
