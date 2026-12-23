#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
runtime=/run/marble-halium-wlan-station
[ -f /run/marble-hardware ] && [ -f /run/marble-hardware ]
[ "$(cat "$runtime/boot-id")" = "$(cat /proc/sys/kernel/random/boot_id)" ]
[ -s "$runtime/proof" ]
/usr/libexec/marble-official/busybox timeout -k 1 4 gdbus call --system \
  --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
  --method org.freedesktop.DBus.NameHasOwner fi.w1.wpa_supplicant1 | grep -Fxq '(true,)'
