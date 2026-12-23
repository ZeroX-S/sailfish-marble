#!/bin/sh
set -eu
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
a=$(lxc-info -n android -pH)
[ "$a" -gt 1 ]
echo "container=$a|exe=$(readlink "/proc/$a/exe")|comm=$(cat "/proc/$a/comm")"
for name in marble-ab-mark-successful.service droid-hal-init.service;do
 echo "unit=$name"
 systemctl show "$name" -p DropInPaths -p ConditionResult -p ConditionTimestampMonotonic -p ExecMainStartTimestampMonotonic -p MainPID -p ActiveState -p NRestarts
done
for f in /dev/mapper/sailfish-home /dev/mapper/sailfish-root /dev/sda33;do
 parts=$(stat -Lc '%t %T' "$f");set -- $parts
 id=$(printf '%d:%d' "0x$1" "0x$2")
 echo "mapping=$f|dev=$id"
done
for f in /proc/"$a"/root/system/bin/init /proc/"$a"/root/system/bin/on-post-data.sh;do
 if [ -f "$f" ] && [ ! -L "$f" ];then stat -c 'file=%n|id=%d:%i|attributes=%u:%g:%a' "$f";fi
done
rpm -q --qf 'rpm=%{NEVRA}|%{SHA1HEADER}\n' libhybris libhybris-libEGL libhybris-libGLESv2 libhybris-libhardware libhybris-libsync libhybris-libwayland-egl
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
