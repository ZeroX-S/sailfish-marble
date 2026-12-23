#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
case "$#:${1:-}" in 1:hal|1:supplicant) ;; *) exit 2 ;; esac
[ -f /run/marble-halium-dedicated-kernel ] && [ -s /marble-net/sidecar-root ]
read -r _ profile board < /marble-net/mainline-identity
[ "$profile:$board" = physical:marble ]
guest=$(lxc-info -n android -pH)
case "$guest" in ''|*[!0-9]*|0|1) exit 1 ;; esac
[ "$(readlink /proc/1/ns/user)" = "$(readlink /proc/$guest/ns/user)" ]
[ "$(readlink /proc/1/ns/net)" != "$(readlink /proc/$guest/ns/net)" ]
# A directory fd can reach the real system bus across the mount namespace.
# No new listener, proxy bus or cross-namespace bind mount is involved.
exec 3</run/dbus
exec /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- \
  /dev/marble-wifi-control/busybox unshare -m /dev/marble-wifi-control/enter-android-wifi.sh "$1"
