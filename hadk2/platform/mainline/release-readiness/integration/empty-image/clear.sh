#!/bin/sh
# Retire the explicit, checksum-bound package cache only, never an OS tree.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
d=/run/CACHE_ID
case "$d" in /run/mbl-clean9.????????) ;;*)exit 70;;esac
[ "$(readlink -f "$d")" = "$d" ] && [ "$(stat -c %u:%g:%a "$d")" = 0:0:700 ]
[ "$(findmnt -nr -o FSTYPE --target "$d")" = tmpfs ]
[ "$(findmnt -nr -o TARGET --target "$d")" = /run ]
for x in /run/mbl-image9.*;do [ ! -e "$x" ] && [ ! -L "$x" ] ||exit 71;done
cd "$d"
echo 'INPUT_HASH  inputs.sha256'|sha256sum -c -
/usr/libexec/marble-official/busybox sha256sum -s -c inputs.sha256
[ -z "$(find . ! -type d ! -type f -print -quit)" ]
[ "$(find . -type f|wc -l)" = 801 ] && [ "$(find . -type d|wc -l)" = 2 ]
[ "$(find data -name '*.rpm' -type f|wc -l)" = 795 ] && [ ! -L data ]
rm -f data/*.rpm
rmdir data
rm -f board.lst core.lst extras.lst expected.tsv SHA256SUMS inputs.sha256
cd /
rmdir "$d"
[ ! -e "$d" ]
echo "cache_released=1|input=CACHE_ID|rpm_files=795"
