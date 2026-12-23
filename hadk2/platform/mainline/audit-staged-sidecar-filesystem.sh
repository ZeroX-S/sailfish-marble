#!/bin/sh
# Inspect an unmounted private root image from the verified V9 system.
set -eu
umask 077

uuid=$1
bytes=$2
case "$uuid" in ''|*[!0-9a-f-]*) exit 2 ;; esac
[ "${#uuid}" = 36 ]
case "$bytes" in ''|*[!0-9]*) exit 2 ;; esac
image=/var/lib/marble-halium-stage/5.3.0.26/sidecar-$uuid.ext4
[ -f "$image" ] && [ ! -L "$image" ] && [ "$(stat -c %s "$image")" = "$bytes" ]
[ "$(blkid -p -s UUID -o value "$image")" = "$uuid" ]
associated=$(losetup -j "$image")
[ -z "$associated" ]

work=$(mktemp -d /run/marble-rootfs-audit.XXXXXXXX)
cleanup()
{
    result=$?
    trap - EXIT HUP INT TERM
    if mountpoint -q "$work/root"; then umount "$work/root" || result=1; fi
    find "$work" -xdev -depth -delete || result=1
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
audit_result=0
e2fsck -fn "$image" > "$work/check.log" 2>&1 || audit_result=$?
printf 'marble_sidecar_filesystem_audit|uuid=%s|e2fsck_exit=%s|mode=read-only\n' "$uuid" "$audit_result"
sed -n '1,40p' "$work/check.log"
[ "$audit_result" = 0 ]
mkdir "$work/root"
mount -t ext4 -o loop,ro,noload,nodev,nosuid,noexec "$image" "$work/root"
awk -F: '$1 == "root" {print "marble_sidecar_root_account|uid=" $3 "|gid=" $4 "|home=" $6 "|shell=" $7; found++}
    END {if (found != 1) exit 1}' "$work/root/etc/passwd"
awk -F: '$1 == "root" {
    state="set"
    if ($2 == "") state="empty"
    else if ($2 ~ /^[!*]/) state="locked"
    print "marble_sidecar_root_auth|password_state=" state
    found++
} END {if (found != 1) exit 1}' "$work/root/etc/shadow"
awk '/^(passwd|group|shadow|hosts):/ {print "marble_sidecar_nss|" $0}' "$work/root/etc/nsswitch.conf"
for path in etc/passwd etc/shadow etc/group bin/sh usr/bin/droid/marble-halium-mount.sh; do
    stat -Lc 'marble_sidecar_file|name=%n|size=%s|mode=%a|owner=%u:%g' "$work/root/$path"
done
printf 'marble_sidecar_filesystem_audit=ready|uuid=%s|mode=read-only\n' "$uuid"
