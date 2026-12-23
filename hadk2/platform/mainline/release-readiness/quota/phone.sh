#!/bin/sh
# Caller pins the SSH identity, uname, boot ID, user and probe bytes.
set -eu
umask 077
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
[ "$(id -u defaultuser)" = 100000 ]
[ "$(findmnt -rn -o SOURCE,FSTYPE --target /home/defaultuser)" = '/dev/mapper/sailfish-home ext4' ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(systemctl --failed --no-legend|wc -l)" = 0 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
echo "f464d048aa8b8ec114a343f993ce6ae3b66966d093d3c9556a5db14b009103fc  $PROBE" |sha256sum -c -
case "${QUOTA_MODE:-inspect}" in inspect|measure) ;; *)exit 26;;esac
w=$(mktemp -d /run/marble-usage.XXXXXXXX)
trap 'rm -f "$w/account";rmdir "$w"' EXIT
cp "$PROBE" "$w/account"
chmod 711 "$w";chmod 755 "$w/account"
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
echo "run=${w##*/}"
echo "action=${QUOTA_MODE:-inspect}"
rc=0
/usr/libexec/marble-official/busybox timeout -k 1 10 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C HOME=/nonexistent "$w/account" "${QUOTA_MODE:-inspect}" || rc=$?
echo "exit=$rc|failed=$(systemctl --failed --no-legend|wc -l)|display=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
exit "$rc"
