#!/bin/sh
# Read only. Observe the normal service processes and a cold build slot.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|os=5.3.0.26|kernel=$(uname -r)|arch=$(uname -m)"
date -u +%FT%TZ
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 4 ssu status |grep -Ei 'release|flavour|brand|model|domain' || :
rpm -q --qf 'installed=%{NEVRA}\n' mce sensorfw-qt5 adaptation-marble-sensorfw-als adaptation-marble-native-aw88263s
rpm -qf /usr/libexec/marble-official/mce/mce
for name in mce sensorfwd dsme-server pulseaudio lipstick usb_moded;do
 p=$(pidof "$name")
 echo "identity=$name|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
done
sha256sum /usr/libexec/marble-official/mce/mce /proc/"$(pidof mce)"/exe /usr/lib64/mce/modules/filter-brightness-als.so
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
echo "display=$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_display_status)"
echo "service_failures=$(systemctl --failed --no-legend|wc -l)"
echo "batt_temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)|charge=$(cat /sys/class/power_supply/qcom-battmgr-bat/capacity)"
echo "available_kib=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)|run_kib=$(df -Pk /run | awk 'END{print $4}')"
cat /proc/loadavg
for path in /run/marble-alscc.* /run/marble-usbcc.* /run/marble-als-live.*;do
 if [ -e "$path" ];then echo pending_build_or_trial;exit 21;fi
done
for cmd in cc1 cc1plus gcc g++ ninja make rpmbuild ld;do
 if pidof "$cmd" >/dev/null;then echo "busy=$cmd";exit 22;fi
done
echo "cpu0=$(cat /sys/devices/system/cpu/cpu0/online 2>/dev/null||echo fixed)"
command -v flock || :
echo "build_slot=idle"
