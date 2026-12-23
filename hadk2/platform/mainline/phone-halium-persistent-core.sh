#!/bin/sh
# Permit autonomous core services only with the selected installed package bytes.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C

[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
[ -f /marble-net/persistent-boot ] && [ -s /marble-net/sidecar-root ]
read -r run profile board < /marble-net/mainline-identity
[ "$profile:$board" = physical:marble ]
cd /
sha256sum -c /marble-debug/persistent-core.sha256 >/dev/null
while read -r target path extra; do
    [ -z "$extra" ] && [ -L "$path" ] && [ "$(readlink "$path")" = "$target" ]
done < /marble-debug/persistent-core-links
: > /run/marble-halium-matching-wlan-module
printf 'marble_halium_persistent_core=ready|run=%s|boot_id=%s|packages=verified\n' \
    "$run" "$(cat /proc/sys/kernel/random/boot_id)"
