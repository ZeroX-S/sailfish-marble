#!/bin/sh
# Seed the OEM RFS service from the board's persist partition in a private mount.
set -eu
umask 077
[ "$#" = 2 ]
device=$1
destination=$2
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
[ "$device" = /dev/disk/by-partlabel/persist ] && [ -b "$device" ]
[ "$(blkid -p -s TYPE -o value "$device")" = ext4 ]
[ -d "$destination" ] && [ ! -L "$destination" ]
[ "$(stat -f -c %T "$destination")" = tmpfs ]

work=$(mktemp -d /run/marble-rfs-seed.XXXXXXXX)
cleanup()
{
    code=$?
    trap - EXIT
    if mountpoint -q "$work"; then umount "$work" || code=1; fi
    rmdir "$work" || code=1
    exit "$code"
}
trap cleanup EXIT
mount -t ext4 -o ro,noload,nodev,nosuid,noexec "$device" "$work"
findmnt -nr -o OPTIONS --mountpoint "$work" | grep -Eq '^ro(,|$)'
for path in rfs/msm/mpss rfs/shared hlos_rfs/shared; do
    mkdir -p "$destination/$path"
    part=$path
    while [ -n "$part" ]; do
        [ ! -L "$work/$part" ]
        case "$part" in */*) part=${part%/*} ;; *) break ;; esac
    done
    [ -d "$work/$path" ] || continue
    [ -z "$(find "$work/$path" -xdev ! -type d ! -type f -print -quit)" ]
    cp -R -P "$work/$path/." "$destination/$path/"
done
chmod -R u=rwX,go= "$destination"
chown -R 2903:2903 "$destination"
find "$destination" -type f | awk 'END {printf "marble_halium_tftp_rfs_seed=ready|files=%d\n", NR}'
