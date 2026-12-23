#!/bin/sh
set -eu
[ "$(lxc-info -n android -pH)" = 1445 ]
[ "$(awk '{print $22}' /proc/1445/stat)" = 1426 ]
[ "$(readlink /proc/1445/exe)" = /system/bin/init ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|container=1445"
for dir in /sys/class/power_supply /proc/1445/root/sys/class/power_supply;do
 for p in "$dir"/*;do
  [ -d "$p" ] ||continue
  echo "scope=$dir|key=${p##*/}|type=$(cat "$p/type")|target=$(readlink "$p"||:)|key_id=$(stat -Lc %d:%i "$p")"
  for f in capacity voltage_now current_now temp;do
    [ ! -f "$p/$f" ] ||stat -Lc "%n %u:%g:%a" "$p/$f"
  done
 done
done
awk '$5=="/sys"||$5=="/sys/class/power_supply"{print $5,$6}' /proc/1445/mountinfo
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temperature=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
