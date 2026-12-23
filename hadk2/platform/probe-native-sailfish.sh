#!/bin/sh
set -eu

old_boot_id=${1:-}

blocked()
{
    printf 'marble_native_boot=blocked|reason=%s\n' "$1"
    exit 1
}

[ -r /etc/sailfish-release ] || blocked missing-sailfish-release
. /etc/sailfish-release
[ "${ID:-}" = sailfishos ] || blocked wrong-os
[ -n "${VERSION_ID:-}" ] || blocked missing-release-version

IFS= read -r init < /proc/1/comm || blocked missing-pid1
[ "$init" = systemd ] || blocked pid1-is-not-systemd
root_mount=$(stat -Lc '%d:%i' /) || blocked current-root-unreadable
init_mount=$(stat -Lc '%d:%i' /proc/1/root) || blocked pid1-root-unreadable
[ "$root_mount" = "$init_mount" ] || blocked different-root-from-pid1

tree=/proc/device-tree
[ -r "$tree/model" ] || blocked missing-hardware-model
model=$(tr -d '\000' < "$tree/model")
case "$model" in
    *[Mm]arble*) ;;
    *) blocked wrong-hardware-model ;;
esac

IFS= read -r boot_id < /proc/sys/kernel/random/boot_id || blocked missing-boot-id
[ -n "$boot_id" ] && [ "$boot_id" != "$old_boot_id" ] || blocked unchanged-boot-id
printf 'marble_native_boot=ready|release=%s|pid1=%s|boot_id=%s|kernel=%s\n' \
    "$VERSION_ID" "$init" "$boot_id" "$(uname -r)"
