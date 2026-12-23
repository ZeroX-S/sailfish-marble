#!/bin/sh
# Observe public temperature and pressure counters. No writes to kernel or system bus properties.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b|kernel=$(uname -r)|os=5.3.0.26"
date -u +%FT%TZ
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 4 ssu status |grep -E 'Device model|Release|Domain'
for proc in lipstick mce pulseaudio sensorfwd dsme-server localsearch-3;do
 pid=$(pidof "$proc")
 echo "process=$proc|pid=$pid|start=$(awk '{print $22}' "/proc/$pid/stat")"
 case "$proc" in
 mce|dsme-server)
   grep -E '^Cap(Eff|Bnd)|^Uid|^Gid|^NoNewPrivs|^Seccomp:' "/proc/$pid/status"
   awk '$2~/x/ && $6~/^\/usr\/lib64\/(mce|dsme)\// {print "module=" $6}' "/proc/$pid/maps"|sort -u
   for path in /proc/"$pid"/fd/*;do
       target=$(readlink "$path"||:)
       case "$target" in /proc/pressure/memory|/dev/memnotify|/dev/watchdog*) echo "handle=$proc|path=$target";;esac
   done;;
 esac
done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|failed=$(systemctl --failed --no-legend|wc -l)"
rpm -q --qf 'installed=%{NEVRA}|%{SHA1HEADER}\n' mce dsme adaptation-marble-dsme-temperature adaptation-marble-mce-memory adaptation-marble-native-aw88263s
rpm -V --noscripts mce dsme adaptation-marble-dsme-temperature adaptation-marble-mce-memory adaptation-marble-native-aw88263s
echo 'files_verified=5'
for p in /usr/lib64/mce/modules/marble-mempsi.so /usr/lib64/dsme/marble-thermal.so /etc/dsme/modules.conf /etc/mce/*marble*;do
 [ -f "$p" ] && sha256sum "$p"
done
for u in mce dsme;do
 systemctl show "$u" -p MainPID -p FragmentPath -p DropInPaths -p NRestarts -p ActiveState -p ProtectSystem -p ProtectKernelTunables -p PrivateDevices -p ProtectControlGroups -p MemoryCurrent -p TasksCurrent -p ReadOnlyPaths -p ReadWritePaths
done
for n in battery_temperature core_temperature estimate_surface_temperature;do
 "$bb" timeout -k 1 4 busctl --system --timeout=2 --auto-start=no call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager "$n" |awk -v n="$n" '{print n"="$0}'
done
"$bb" timeout -k 1 4 busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_memory_level|sed 's/^/level=/'
echo "battery_dC=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
for z in /sys/class/thermal/thermal_zone*;do
 type=$(cat "$z/type")
 case "$type" in cpu*-thermal) echo "raw=$type|mC=$(cat "$z/temp")";;esac
done
for f in /proc/pressure/memory /proc/meminfo;do
 grep -E '^(some |full |MemTotal:|MemAvailable:|SwapTotal:|SwapFree:|AnonPages:|SReclaimable:|Cached:|Buffers:|Unevictable:|Mlocked:)' "$f"
done
grep -E '^(oom_kill|pswpin|pswpout|allocstall_normal|pgscan_direct|pgscan_kswapd|pgsteal_kswapd|pgsteal_direct) ' /proc/vmstat
echo "swaps=$(awk 'END{print NR-1}' /proc/swaps)"
for n in /sys/block/zram*/disksize /sys/block/zram*/comp_algorithm /sys/block/zram*/mm_stat /sys/power/mem_sleep /sys/power/suspend_stats/success /sys/power/suspend_stats/fail /sys/power/autosleep /sys/power/wake_lock /sys/power/wake_unlock /sys/fs/cgroup/cgroup.controllers;do
 if [ -r "$n" ];then
   case "$n" in *wake_lock|*wake_unlock) echo "counter=$n|present";;*)echo "counter=$n|$(cat "$n")";;esac
 else echo "counter=$n|absent";fi
done
ls -1 /sys/class/watchdog |sed 's/^/watchdog=/'
echo "barrier=$(stat -c %d:%i /run/display/wayland-0)|end=$(cat /proc/sys/kernel/random/boot_id)"
