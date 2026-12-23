#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for c in /sys/kernel/debug/kgsl/kgsl-3d0/ctx/[0-9]*;do
 head -1 "$c" |awk '
   {n="other"; if($8~/^(lipstick|maliit-server|voicecall-ui|jolla-camera|booster.*|sailfish-device|sailfish-lock|jolla-settings|sailfish-defaul|sailfish-ui|systemui|harbour-audio-d|sailfish-alarm|finger.*|jolla-keyboard|jolla-home|aliendalvik|nemo-qml|compositor|sailfish-input|jolla-startup)$/)n=$8; print "ctx=" $2 "|kind=" $4 "|role="n}' 
done
for i in /usr/bin/lipstick /usr/bin/jolla-camera /usr/bin/maliit-server /usr/libexec/mapplauncherd/booster-*;do
 if [ -x "$i" ];then echo "owner=$i|rpm=$(rpm -qf --qf '%{NAME}|%{VENDOR}' "$i")";fi
done
for n in jolla-camera lipstick maliit-server voicecall-ui harbour-audio-d;do
 p=$(pidof "$n" ||:)
 if [ -n "$p" ] && [ -f "/proc/$p/maps" ];then
    echo "sample=$n|class=$(test -d "/sys/class/kgsl/kgsl/proc/$p" && echo 1||echo 0)"
    awk '$2~/x/&&$6~/libmarble|adreno|libQt5Quick[.]so[.]5|libqwayland|libwayland-egl[.]so/ {print $6}' "/proc/$p/maps"|sort -u
 fi
done
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
