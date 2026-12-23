#!/bin/sh
# Inventory of the read-only donor battery input paths, no HAL invocation.
set -eu
[ "$(lxc-info -n android -pH)" = 1445 ] && [ "$(awk '{print $22}' /proc/1445/stat)" = 1426 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
bb=/usr/libexec/marble-official/busybox
root=/proc/1445/root
for p in vendor/bin/hw/android.hardware.health@2.1-service vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so;do
 f=$root/$p
 echo "library=$p|bytes=$(stat -Lc %s "$f")|mode=$(stat -Lc %u:%g:%a "$f")"
 [ -f "$f" ] && [ ! -L "$f" ]
 sha256sum "$f"
 "$bb" strings "$f" |grep -E '(^|/| )battery/capacity|^/sys/class/power_supply|battery_path|^persist[.]vendor[.]battery|qcom-battmgr|healthd[.]so|battery_name' |head -32
done
for p in /sys/class/power_supply/qcom-battmgr-bat /proc/1445/root/sys/class/power_supply/qcom-battmgr-bat;do
 echo "supply=$p|type=$(cat "$p/type")|capacity=$(cat "$p/capacity")|inode=$(stat -Lc %i "$p/capacity")"
done
echo "lxc=$(lxc-info -n android -pH)|boot=$(cat /proc/sys/kernel/random/boot_id)"
