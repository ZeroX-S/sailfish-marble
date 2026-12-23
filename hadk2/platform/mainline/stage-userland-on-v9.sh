#!/bin/sh
# Store a verified Halium archive or sidecar on the existing UFS root.
set -eu
export LC_ALL=C
umask 077

fail()
{
    printf 'marble_staged_userland=blocked|reason=%s\n' "$1" >&2
    exit 1
}

check_sidecar=no
sidecar_uuid=
transfer_timeout=240
case "${1:-}" in
    --check-sidecar)
        [ "$#" -eq 3 ] || fail expected-sidecar-uuid-and-size
        check_sidecar=yes
        sidecar_uuid=$2
        bytes=$3
        ;;
    *)
        case "$#" in 3|5) ;; *) fail expected-run-id-sha256-and-size ;; esac
        run=$1
        sha=$2
        bytes=$3
        case "$run$sha" in *[!0-9a-f]*) fail invalid-id-or-digest ;; esac
        [ "${#run}" -eq 16 ] && [ "${#sha}" -eq 64 ] || fail invalid-archive-identity
        name=$sha.cpio.gz
        if [ "$#" -eq 5 ]; then
            [ "$4" = --sidecar ] || fail unexpected-option
            sidecar_uuid=$5
            transfer_timeout=900
        fi
        ;;
esac
max_bytes=2684354560
if [ "$check_sidecar" = yes ] || [ "$#" -eq 5 ]; then
    printf '%s\n' "$sidecar_uuid" | grep -Eq '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' ||
        fail invalid-sidecar-uuid
    name=sidecar-$sidecar_uuid.ext4
    max_bytes=8589934592
fi
case "$bytes" in ''|*[!0-9]*) fail invalid-size ;; esac
[ "$bytes" -gt 0 ] && [ "$bytes" -le "$max_bytes" ] || fail invalid-size
[ "$(id -u)" = 0 ] || fail root-required
grep -Fxq ID=sailfishos /etc/sailfish-release &&
    grep -Fxq VERSION_ID=5.3.0.22 /etc/sailfish-release || fail expected-installed-v9
grep -q 'androidboot.slot_suffix[[:space:]]*=[[:space:]]*"_b"' /proc/bootconfig || fail expected-slot-b

userdata=
for info in /sys/class/block/*/uevent; do
    [ -r "$info" ] && grep -Fxq PARTNAME=userdata "$info" || continue
    [ -z "$userdata" ] || fail duplicate-userdata
    entry=${info%/uevent}
    userdata=$(cat "$entry/dev")
done
[ -n "$userdata" ] && [ "$(findmnt -nr -o MAJ:MIN,FSTYPE --target /var/lib)" = "$userdata ext4" ] ||
    fail unexpected-var-filesystem

base=/var/lib/marble-halium-stage
directory=$base/5.3.0.26
for path in "$base" "$directory"; do
    [ ! -L "$path" ] || fail linked-stage-directory
    if [ ! -d "$path" ]; then
        [ "$check_sidecar" = no ] || fail missing-stage-directory
        mkdir -m 0700 "$path" || fail create-stage-directory
    fi
    [ "$(readlink -f "$path")" = "$path" ] && [ "$(stat -c '%u:%a' "$path")" = 0:700 ] ||
        fail unexpected-stage-directory
done

target=$directory/$name
if [ "$check_sidecar" = yes ]; then
    [ -f "$target" ] && [ ! -L "$target" ] && [ "$(stat -c '%u:%a:%s' "$target")" = "0:600:$bytes" ] ||
        fail sidecar-file-identity
    [ "$(blkid -p -s UUID -o value "$target")" = "$sidecar_uuid" ] &&
        [ "$(blkid -p -s TYPE -o value "$target")" = ext4 ] &&
        [ "$(blkid -p -s LABEL -o value "$target")" = marble-mainline ] || fail sidecar-filesystem-identity
    printf 'marble_staged_userland=ready|mode=existing-sidecar|bytes=%s|uuid=%s\n' "$bytes" "$sidecar_uuid"
    exit 0
fi

verify()
{
    [ -f "$1" ] && [ ! -L "$1" ] && [ "$(stat -c %s "$1")" = "$bytes" ] &&
        printf '%s  %s\n' "$sha" "$1" | sha256sum -c - >/dev/null
}

if [ -e "$target" ] || [ -L "$target" ]; then
    verify "$target" || fail existing-archive-integrity
    printf 'marble_staged_userland=ready|mode=already-staged|bytes=%s|sha256=%s\n' "$bytes" "$sha"
    exit 0
fi

available=$(df -Pk "$directory" | awk 'NR==2 {print $4}')
case "$available" in ''|*[!0-9]*) fail storage-capacity ;; esac
[ "$available" -ge "$(((bytes + 1023) / 1024 + 65536))" ] || fail insufficient-storage
work=$(mktemp -d "$directory/.incoming.XXXXXX")
incoming=$work/payload
trap 'rm -f -- "$incoming"; rmdir -- "$work"' EXIT
trap 'exit 1' HUP INT TERM

printf 'marble_staged_userland=copying|bytes=%s\n' "$bytes"
curl --fail --silent --show-error --connect-timeout 8 --max-time "$transfer_timeout" --noproxy '*' \
    --output "$incoming" "http://192.168.231.2:18081/$run/rootfs.tar.gz" || fail transfer
verify "$incoming" || fail transferred-archive-integrity
if ! ln "$incoming" "$target"; then
    verify "$target" || fail publish-archive
fi
sync
printf 'marble_staged_userland=ready|mode=verified-ufs-copy|bytes=%s|sha256=%s\n' "$bytes" "$sha"
