#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\0' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo boot=$(cat /proc/sys/kernel/random/boot_id)
grep '^VERSION_ID=' /etc/sailfish-release
for svc in mce dsme sensorfwd marble-halium-hwc2-session marble-halium-camera marble-halium-audio-prepare sshd.socket; do
 printf 'unit=%s|' "$svc"
 systemctl show "$svc" -p ActiveState -p MainPID -p Result -p NRestarts |tr '\n' '|'
 echo
done
for s in lipstick pulseaudio jolla-camera;do echo "$s=$(pidof "$s" || :)";done
for f in /sys/fs/ext4/*/errors_count /sys/power/suspend_stats/success /sys/power/suspend_stats/fail /sys/class/power_supply/qcom-battmgr-bat/temp;do echo "$f=$(cat "$f")";done
rpm -q mce dsme adaptation-marble-native-aw88263s adaptation-marble-ssu-devices adaptation-marble-iris-firmware-path || :
mountpoint /sys/fs/cgroup || :
cat /proc/pressure/memory
grep -E '^(MemTotal|MemFree|MemAvailable|Active\(file\)|Inactive\(file\)|Cached|SwapFree|SwapTotal|PageTables|Shmem|SReclaimable|SUnreclaim|Slab|AnonPages|Cma(Total|Free)):' /proc/meminfo
for file in /sys/fs/cgroup/memory.* /sys/fs/cgroup/cgroup.controllers;do [ -f "$file" ] && echo "$file";done
pid=$(pidof mce)
grep -E '^(Uid|Gid|CapEff):' /proc/$pid/status
awk '$6~/mce\/modules/ {print $6}' /proc/$pid/maps|sort -u
grep -i 'Mem\|Module' /etc/mce/*.ini /etc/mce/*.conf |grep -E 'memnotify|mempressure|^.*Modules|ModulePath|^.*\[Module'|head -26 || :
for i in /etc/mce/*.ini /etc/mce/*.conf /var/lib/mce/* /etc/gconf/gconf.xml.defaults/*;do [ ! -f "$i" ] || grep -E '(^|/)(memnotify|mempressure)/' "$i"||:; done
mcetool --get-memory-level 2>/dev/null || :
busctl --system --timeout=3 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_memory_level
for n in core_temperature battery_temperature estimate_surface_temperature get_thermal_state;do
 printf '%s=' "$n";busctl --system --timeout=3 --auto-start=no call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager "$n" || :
done
for f in /sys/class/thermal/thermal_zone*;do
 echo "zone=${f##*/}|$(cat "$f/type")|$(cat "$f/temp" 2>/dev/null||echo unreadable)|$(readlink -f "$f/device" || :)"
done
for f in /sys/class/hwmon/hwmon*;do [ ! -f "$f/name" ] || echo "hwmon=${f##*/}|$(cat "$f/name")";done
ls -lah /etc/dsme/ /usr/lib*/dsme/*thermal* /usr/lib*/mce/modules/*mem* 2>/dev/null||:
ls -l /usr/share/csd/settings.d/
ssu-sysinfo -f|sort
rpm -ql mce |grep -E 'conf|\.ini$|modules/mem'
dmesg |grep -iE 'thermal|tsens|spmi.adc|watchdog|vpu20_4v|iris ' |tail -45|cut -c1-190
journalctl -b -u mce -u dsme --no-pager -o cat|grep -Ei 'memnotify|mempressure|memory.*level|thermal|watchdog'|tail -22|cut -c1-184
for f in /vendor/etc/thermal-engine.conf /vendor/etc/thermald-devices.conf;do echo "$f"; head -c 300 "$f" |tr -cd '[:print:]\n';echo;done
