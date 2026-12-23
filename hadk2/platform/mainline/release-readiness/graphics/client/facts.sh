#!/bin/sh
# Only public compositor/socket and graphics metadata. No connection or input.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|os=5.3.0.26|kernel=$(uname -r)|arch=$(uname -m)"
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 3 ssu status |grep -E 'Device model|Release|Domain' ||:
for command in wayland-info weston-info wayland-scanner;do command -v "$command" ||:;done
rpm -q --qf 'package=%{NEVRA}|%{SHA1HEADER}\n' wayland wayland-egl qt5-qtwayland-wayland_egl lipstick-qt5 lipstick-jolla-home-qt5 libhybris libhybris-libEGL libhybris-libGLESv2 libhybris-libwayland-egl sailjail adaptation-marble-native-aw88263s
if rpm -q adaptation-marble-private-turnip;then exit 4;fi
for p in /run/display /run/display/wayland-0 /run/user/100000 /dev/kgsl-3d0 /dev/dri/renderD128 /usr/libexec/marble-turnip;do
 if [ -e "$p" ];then stat -c 'meta=%n|%F|%u:%g:%a' "$p";else echo "absent=$p";fi
done
for proc in lipstick mce pulseaudio sensorfwd dsme-server;do
 id=$(pidof "$proc")
 echo "process=$proc|pid=$id|start=$(awk '{print $22}' "/proc/$id/stat")|uid=$(stat -c %u "/proc/$id")"
done
pid=$(pidof lipstick)
awk '$2~/x/ && $6~/libwayland|lipstick|libQt5.*Wayland|libhybris|libEGL|libGLES|libhwcomposer|libgralloc|libmarblecoveralpha/ {print "renderer="$6}' /proc/"$pid"/maps|sort -u
for x in /usr/lib64/libwayland-client.so.0 /usr/lib64/libwayland-egl.so.1 /usr/lib64/libwayland-server.so.0 /usr/lib64/libEGL.so.1 /usr/lib64/libGLESv2.so.2 /usr/lib64/qt5/plugins/platforms/libqwayland-egl.so;do
 if [ -f "$x" ];then sha256sum "$x";rpm -qf "$x";fi
done
kg=/sys/class/kgsl/kgsl-3d0
echo "gpu=$(cat "$kg/gpu_model")|status=$(cat "$kg/device/power/runtime_status")"
echo "faults=$(cat "$kg/gpufaults")"
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|battery=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "uid=$(id -u defaultuser)|gid=$(id -g defaultuser)"
echo "system_failed=$(systemctl --failed --no-legend |wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)|uptime=$(cut -d' ' -f1 /proc/uptime)"
