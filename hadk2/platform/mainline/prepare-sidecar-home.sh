#!/bin/sh
# Prepare a dedicated home filesystem inside the active private sidecar root.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_sidecar_home_prepare=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$#" = 1 ] || fail expected-size-mib
mib=$1
case "$mib" in ''|0*|*[!0-9]*|?????*) fail expected-size-mib ;; esac
[ "$mib" -ge 64 ] || fail home-size
[ "$(id -u)" = 0 ] && [ -s /marble-net/sidecar-root ] &&
    [ -f /run/marble-halium-dedicated-kernel ] || fail private-sidecar
read -r _ profile board < /marble-net/mainline-identity || fail boot-profile
case "$profile:$board" in physical:marble|qemu-virtio:other) ;; *) fail boot-profile ;; esac
root=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
case "$root" in /dev/loop[0-9]*' ext4') ;; *) fail private-sidecar ;; esac
[ "$(findmnt -nr -o TARGET --target /home)" = / ] &&
    [ -d /home ] && [ ! -L /home ] || fail existing-home-mount
[ ! -e /dev/sailfish/home ] && [ ! -L /dev/sailfish/home ] || fail existing-home-device
sessions=$(systemctl list-units 'user@*.service' 'autologin@*.service' \
    --type=service --state=active,activating,deactivating --no-legend)
[ -z "$sessions" ] || fail user-session-active

base=/var/lib
[ "$(realpath "$base")" = "$base" ] &&
    [ "$(findmnt -nr -o SOURCE,FSTYPE --target "$base")" = "$root" ] ||
    fail home-image-path
parent=$base/marble-halium
destination=$parent/native-home
mkdir -p -- "$parent"
[ "$(realpath "$parent")" = "$parent" ] &&
    [ "$(findmnt -nr -o SOURCE,FSTYPE --target "$parent")" = "$root" ] ||
    fail home-image-path
available=$(df -Pk "$parent" | awk 'NR == 2 {print $4}')
[ "$available" -ge "$((mib * 1024))" ] || fail insufficient-sidecar-space
[ ! -e "$destination" ] && [ ! -L "$destination" ] || fail existing-home-image

work=$(mktemp -d "$parent/.home-prepare.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
image=$work/home.ext4
bytes=$((mib * 1024 * 1024))
dd if=/dev/zero of="$image" bs=1048576 count=0 seek="$mib"
mkfs.ext4 -q -F -L marble-home -m 0 -d /home "$image"
e2fsck -fn "$image"
uuid=$(blkid -p -s UUID -o value "$image")
[ -n "$uuid" ] && [ "$(stat -c '%u:%a:%s' "$image")" = "0:600:$bytes" ] ||
    fail image-identity
printf '%s %s\n' "$uuid" "$bytes" > "$work/identity"
mv -T -- "$work" "$destination"
printf 'marble_sidecar_home_prepare=ready|uuid=%s|bytes=%s|format=ext4\n' "$uuid" "$bytes"
