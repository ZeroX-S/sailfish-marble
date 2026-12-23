#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
for tool in timeout unshare chroot setpriv runuser busctl dbus-daemon gdbus dsme-server mce;do command -v "$tool" || :;done
unshare --help |grep -E 'mount|fork|kill-child|pid|net|ipc|propagation' || :
readlink -f /proc/$(pidof mce)/exe
readlink -f /proc/$(pidof dsme-server)/exe
for p in /usr /usr/lib64/mce /lib /lib64 /sbin /bin /etc/mce /etc/dsme /etc/thermalmanager*;do [ ! -e "$p" ] ||stat -c '%F %n' "$p";done
for name in dbusproxy thermalmanager thermalsensor_generic marble-thermal dbusautoconnector;do stat -c "%n %a" "/usr/lib64/dsme/$name.so";done
find /usr/lib64/dsme -maxdepth 1 -name '*.so' |grep -E 'thermal|dbus'
ls -1 /etc/mce/|head -13
ls /etc/*thermal* 2>/dev/null |head -8||:
ls /sys/class/thermal/thermal_zone*/type |wc -l
sha256sum /proc/$(pidof mce)/exe /proc/$(pidof dsme-server)/exe
echo end=$(cat /proc/sys/kernel/random/boot_id)
