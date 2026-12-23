#!/bin/sh
# Sensor readings and service identity only. No action is sent to an actuator.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b|kernel=$(uname -r)"
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 5 journalctl --no-pager -b -1 _PID=1 -n 320 -o cat |awk '
/Stopping /{stopping++}/Stopped /{stopped++}/(reboot.target|Reboot|reboot|Shutting down|Shutdown)/{shutdown++}END{print "systemd_lines="NR"|stopping="stopping+0"|stopped="stopped+0"|shutdown="shutdown+0}'
"$bb" timeout -k 1 5 journalctl -b -1 --no-pager -o cat -u systemd-logind -n 60 |awk '
/(going down for reboot|rebooting|reboot[.]|Rebooting)/{reboots++}/[Pp]ower key/{p++}END{print "logind_lines="NR"|reboots="reboots+0"|power_keys="p+0}'
"$bb" timeout -k 1 5 journalctl -b --no-pager -o cat -u mce -n 600 |awk '
/([Bb]acklight|brightness).*(failed|not permitted|Invalid argument|error)/{writes++}/critical|CRIT/{crit++}END{print "mce_lines="NR"|backlight_errors="writes+0"|critical="crit+0}'
for n in 1 2 3 4;do
 m=$(pidof mce); d=$(pidof dsme-server)
 v=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)
 echo "sample=$n|time=$(cut -d' ' -f1 /proc/uptime)|battery_raw=$v|mce=$m|dsme=$d|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 for key in battery_temperature core_temperature estimate_surface_temperature;do
  out=$(busctl --system --timeout=2 --auto-start=no call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager "$key")
  echo "$key=$out"
 done
 for z in /sys/class/thermal/thermal_zone*;do
  read -r kind < "$z/type"
  case "$kind" in cpu*-thermal) cat "$z/temp";;esac
 done |awk '{if ($1>peak)peak=$1}END{print "cpu_zones="NR"|peak_mc="peak+0}'
 level=$(busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_memory_level)
 echo "memory=$level|psi=$(awk '$1=="some"{print $NF}' /proc/pressure/memory)|oom=$(awk '$1=="oom_kill"{print $2}' /proc/vmstat)"
 if [ "$n" != 4 ];then sleep 6;fi
done
for file in /etc/mce/*memnot* /etc/mce/*marble*; do if [ -f "$file" ];then sha256sum "$file";fi;done
echo "root=$(findmnt -nr -o SOURCE --mountpoint /)|home=$(findmnt -nr -o SOURCE --mountpoint /home)|end=$(cat /proc/sys/kernel/random/boot_id)"
