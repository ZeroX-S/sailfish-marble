#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for app in unshare busctl dbus-daemon chroot mount sh awk;do
 path=$(command -v "$app")
 echo "$app=$(readlink -f "$path")"
done
unshare --help |grep -E 'mount|net|ipc|pid|propagation|kill-child|fork'
for p in /bin /usr/bin /lib /lib64 /usr/lib64 /usr/lib/locale /usr/share/dbus-1;do
 [ ! -e "$p" ] || stat -c '%n %F' "$p"
done
for p in /run/marble-usb-private.* /usr/lib/systemd/system/usb-moded.service.d/95-marble-profiles.conf;do [ ! -e "$p" ] ||exit 2;done
echo 'tmp_roots=0'
