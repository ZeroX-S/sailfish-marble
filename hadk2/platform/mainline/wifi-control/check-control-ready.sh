#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
runtime=/run/marble-halium-wlan-station
[ -f /run/marble-halium-dedicated-kernel ] && [ -s /marble-net/sidecar-root ]
[ "$(cat "$runtime/boot-id")" = "$(cat /proc/sys/kernel/random/boot_id)" ]
[ -s "$runtime/proof" ]
/marble-net/.watchdog/busybox timeout -k 1 4 gdbus call --system \
  --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
  --method org.freedesktop.DBus.NameHasOwner fi.w1.wpa_supplicant1 | grep -Fxq '(true,)'
