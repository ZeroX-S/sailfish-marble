#!/bin/sh
# No CSD program invocation or hardware tests.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)|os=5.3.0.26"
date -u +%FT%TZ
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 3 ssu status|grep -E 'Device model|Release|Domain'
for proc in lipstick pulseaudio mce dsme-server sensorfwd localsearch-3 csd;do
 for pid in $(pidof "$proc" 2>/dev/null||:);do
    echo "process=$proc|pid=$pid|start=$(awk '{print $22}' "/proc/$pid/stat")"
 done
done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|battery=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "socket=$(stat -c %d:%i /run/display/wayland-0)|failed=$(systemctl --failed --no-legend|wc -l)"
rpm -q --qf 'installed=%{NEVRA}|%{SHA1HEADER}\n' ssu-sysinfo adaptation-marble-ssu-devices adaptation-marble-native-aw88263s
rpm -V --noscripts adaptation-marble-ssu-devices adaptation-marble-native-aw88263s
for pkg in csd csd-content-default csd-mtk csd-content-shimmer;do
 if rpm -q "$pkg" >/dev/null;then echo "present=$pkg";else echo "absent=$pkg";fi
done
for d in /etc/csd /usr/share/csd /usr/share/csd/settings.d /etc/ssu /etc/ssu/features.d;do
 if [ -d "$d" ];then
   for child in "$d"/*;do
       [ -e "$child" ] ||continue
       if [ -d "$child" ];then echo "dir=$child";continue;fi
       echo "config=$child"
       case "$child" in /usr/share/csd/settings.d/*.ini)
           rpm -qf "$child" ||:
           sha256sum "$child"
           grep -E '^(\[|[A-Za-z0-9_-]+=[01]$)' "$child"|head -65 ||:;;
       esac
   done
 fi
done
"$bb" timeout -k 1 3 ssu-sysinfo -f |sort
"$bb" timeout -k 1 3 ssu-sysinfo -k |sort
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
