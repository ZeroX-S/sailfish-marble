#!/bin/sh
# Write or verify a boot-scoped marker in the isolated writable Sailfish root.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_sidecar_state=blocked|reason=%s\n' "$1" >&2
    exit 1
}

case "$#:${2:-}" in
    2:--write) mode='write' ;;
    4:--check) mode='check' ;;
    *) fail expected-boot-id-and-write-or-check ;;
esac
boot=$1
prior=$boot
uuid_pattern='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
if [ "$mode" = check ]; then
    prior=$3
    printf '%s\n' "$prior" | grep -Eq "$uuid_pattern" || fail invalid-prior-boot
    [ "$prior" != "$boot" ] || fail same-boot
    printf '%s\n' "$4" | grep -Eq '^[0-9a-f]{64}$' || fail invalid-checksum
fi
[ "$(id -u):$(uname -r)" = 0:7.2.8 ] || fail kernel-or-uid
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] || fail boot-identity

net=/marble-net
read -r run profile board < "$net/mainline-identity" || fail missing-runtime-identity
case "$profile:$board" in physical:marble|qemu-virtio:other) ;; *) fail runtime-identity ;; esac
read -r uuid < "$net/sidecar-root" || fail missing-sidecar-identity
read -r userdata < "$net/sidecar-userdata" || fail missing-userdata-identity
printf '%s\n' "$uuid" | grep -Eq "$uuid_pattern" || fail invalid-sidecar-identity
case "$userdata" in ''|*[!a-zA-Z0-9_-]*) fail invalid-userdata ;; esac
stage_event="marble_halium_phone_stage=reading-storage|id=$run|boot_id=$boot|source=sidecar|uuid=$uuid|root=ext4"
grep -Fxq "$stage_event" "$net/www/stage.log" || fail stage-identity
read -r source filesystem <<EOF
$(findmnt -nr -o SOURCE,FSTYPE --target /)
EOF
case "$source:$filesystem" in /dev/loop[0-9]*:ext4) ;; *) fail unexpected-root-filesystem ;; esac
root_device=$(findmnt -nr -o MAJ:MIN --target /)
if findmnt -n --source "/dev/$userdata" >/dev/null; then fail userdata-visible; fi
if [ -f "$net/sidecar-storage" ]; then
    [ "$(cat "$net/sidecar-storage")" = ram-copy ] || fail unknown-sidecar-storage
    device_dir=/sys/class/block/$userdata
    [ "$(cat "$device_dir/ro")" = 1 ] || fail userdata-writable
    if awk -v dev="$(cat "$device_dir/dev")" '$3 == dev { found = 1 } END { exit !found }' /proc/self/mountinfo; then
        fail userdata-visible
    fi
    printf 'marble_sidecar_storage=ready|mode=ram-copy|userdata=unmounted-read-only|boot_id=%s\n' "$boot"
fi

state=/var/lib/marble-sidecar-state
[ ! -L "$state" ] && [ "$(findmnt -nr -o MAJ:MIN --target /var/lib)" = "$root_device" ] ||
    fail unexpected-state-directory
if [ ! -d "$state" ]; then
    [ "$mode" = write ] || fail missing-state-directory
    mkdir -m 0700 "$state" || fail create-state-directory
fi
[ "$(readlink -f "$state")" = "$state" ] &&
    [ "$(stat -c '%u:%a' "$state")" = 0:700 ] &&
    [ "$(findmnt -nr -o MAJ:MIN --target "$state")" = "$root_device" ] || fail unexpected-state-directory

marker=$state/$prior.txt
payload="marble_sidecar_state|run=$run|uuid=$uuid|origin_boot_id=$prior"
if [ "$mode" = write ] && [ ! -e "$marker" ] && [ ! -L "$marker" ]; then
    pending=$(mktemp "$state/.marker.XXXXXXXX")
    trap 'rm -f -- "$pending"' EXIT
    printf '%s\n' "$payload" > "$pending"
    ln "$pending" "$marker" || [ -f "$marker" ] || fail publish-marker
fi
[ -f "$marker" ] && [ ! -L "$marker" ] &&
    [ "$(stat -c '%u:%a' "$marker")" = 0:600 ] ||
    fail marker-readback
marker_value=$(cat "$marker") || fail marker-readback
if [ "$mode" = check ]; then
    # A newer temporary kernel can mount the same sidecar.
    origin_run=${marker_value#marble_sidecar_state|run=}
    origin_run=${origin_run%%|*}
    printf '%s\n' "$origin_run" | grep -Eq '^[0-9a-f]{16}$' || fail marker-run-id
    payload="marble_sidecar_state|run=$origin_run|uuid=$uuid|origin_boot_id=$prior"
fi
[ "$marker_value" = "$payload" ] || fail marker-readback
sha=$(sha256sum "$marker")
sha=${sha%% *}
if [ "$mode" = check ]; then
    [ "$sha" = "$4" ] || fail marker-digest
else
    sync -f "$state"
fi
printf 'marble_sidecar_state=ready|mode=%s|boot_id=%s|origin_boot_id=%s|uuid=%s|sha256=%s\n' \
    "$mode" "$boot" "$prior" "$uuid" "$sha"
