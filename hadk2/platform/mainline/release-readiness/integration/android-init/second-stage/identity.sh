#!/bin/sh
# Read only, rooted in this boot's pinned LXC init.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -E '^(VERSION_ID|ID)=' /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "kernel=$(uname -r)|machine=$(uname -m)|boot=$(cat /proc/sys/kernel/random/boot_id)"
g=$(lxc-info -n android -pH)
[ "$g" = 1445 ] && [ "$(awk '{print $22}' /proc/$g/stat)" = 1426 ] ||exit 30
[ "$(readlink /proc/$g/exe)" = /system/bin/init ] ||exit 31
rpm -q --qf '%{NEVRA}|%{SHA1HEADER}\n' adaptation-marble-halium-official-std adaptation-marble-native-aw88263s lxc
ssu status | grep -Ei 'Release|Device[[:space:]]+brand|Device[[:space:]]+model' || :
for key in lipstick pulseaudio mce sensorfwd;do
 p=$(pidof "$key");echo "owner=$key|id=$p|ticks=$(awk '{print $22}' /proc/$p/stat)"
done
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|battery=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "arguments=$(tr '\000' ' ' </proc/$g/cmdline)"
echo "lxc_args=$(grep -E '^lxc[.](init|cap|mount.auto)' /run/marble-halium/android.conf)"
grep -E '^(Cap|Seccomp|NoNewPrivs)' /proc/$g/status
input=/proc/$g/root
sha256sum /proc/$g/exe
for d in system/bin/init system/bin/linker64 system/bin/getprop system/bin/sh system/bin/toolbox system/bin/toybox system/etc/prop.default system/build.prop vendor/build.prop system/etc/init/hw/init.rc init.environ.rc system/bin/on-post-data.sh vendor/etc/init/android.hardware.health@2.1-service.rc system/etc/init/hwservicemanager.rc;do
 if [ -f "$input/$d" ] && [ ! -L "$input/$d" ];then sha256sum "$input/$d" |sed 's,/proc/[0-9]*/root,,g';else echo "other=$d|link=$(readlink "$input/$d" ||:)";fi
done
grep ' /system/\| /apex/' /proc/$g/maps|awk '!a[$6]++{print $6}'|head -48
grep -E '^(MemAvailable|SwapFree)' /proc/meminfo
echo "android=$g|start=$(awk '{print $22}' /proc/$g/stat)|mount=$(readlink /proc/$g/ns/mnt)"
for i in /run/mbl-estage.* /run/mbl-stage2.*;do [ ! -e "$i" ];done
echo "failed=$(systemctl --failed --no-legend|wc -l)"
