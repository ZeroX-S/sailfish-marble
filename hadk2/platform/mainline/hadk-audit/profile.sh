#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
echo =temperature
for root in /vendor/etc /odm/etc /system/etc /usr/share/droid-configs /var/lib/marble-halium /usr/libexec/marble-official; do
 [ ! -d "$root" ] || find "$root" -maxdepth 4 -iname '*thermal*' -type f 2>/dev/null |head -38
done
for f in /sys/class/power_supply/qcom-battmgr-bat/*; do
 case "${f##*/}" in *temp*|*limit*|*health*|*alert*|*threshold*) echo "$f=$(cat "$f" 2>/dev/null || :)";; esac
done
for n in core_temperature battery_temperature estimate_surface_temperature get_thermal_state;do
 printf '%s=' "$n"; busctl --system --timeout=3 --auto-start=no call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager "$n" || :
done
for f in /sys/class/thermal/thermal_zone*;do
  [ "$(cat "$f/type")" = qcom-battmgr-bat ] || continue
  for file in "$f"/trip_* "$f"/temp "$f"/policy;do [ ! -r "$file" ] || echo "$file=$(cat "$file")";done
done
echo =kernel
for f in /sys/bus/platform/devices/*wdt* /sys/bus/platform/devices/*watchdog* /sys/firmware/devicetree/base/soc@0/*watchdog*;do
 [ -e "$f" ] || continue
 echo "$f"
 [ ! -e "$f/compatible" ] || tr '\000' ' ' < "$f/compatible"
 [ ! -e "$f/status" ] || cat "$f/status" |tr -d '\000'
 echo
done
find /lib/modules/$(uname -r) -iname '*wdt*.ko' -o -name 'qcom-wdt.ko' |head -12
for f in /sys/power/mem_sleep /sys/class/rtc/rtc0/name /sys/class/rtc/rtc0/device/power/wakeup /sys/class/udc/*/state /sys/block/zram0/disksize;do [ ! -r "$f" ] || echo "$f=$(cat "$f")";done
for n in mce dsme-server usb-moded;do p=$(pidof "$n"||:); [ -n "$p" ] || continue; ls -l "/proc/$p/fd" |awk -v p="$n" '/watchdog|memnotify|pressure\/memory|memcg|input\/event|alarmtimer/ {print p,$NF}'|sort -u;done
echo =tools
for n in zramctl mce mcetool rpm csd bluetoothctl systemctl dsmetemperature getprop;do command -v "$n" || :;done
rpm -qa |grep -iE '(^csd|hwcomposer|cgroup|mempressure|memnotify|zram|gralloc|^qt5-qpa|^droid|^sailfish-version|^sailfish-release|^pattern.*hal|^lxc|^buteo|^rpm-ostree|^sensor)' |sort
echo =android
ls -d /vendor /system /odm /apex /var/lib/lxc/android 2>/dev/null || :
for f in /vendor /system /odm;do findmnt -n -o TARGET,FSTYPE,OPTIONS --mountpoint "$f" || :;done
cat /usr/share/ssu/board-mappings.d/10-marble.ini
