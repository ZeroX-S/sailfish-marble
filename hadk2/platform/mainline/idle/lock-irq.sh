#!/bin/sh
set -eu
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
journalctl -k -b --since '-10 min' -o short-monotonic --no-pager |grep -iE 'kgsl.*(AHB|GP[Uu] fault|hang|reset|recovery)' |cut -c1-155|tail -12
for p in /sys/bus/i2c/devices/3-0010 /sys/bus/i2c/devices/3-001a /sys/bus/i2c/devices/4-000c /sys/bus/i2c/devices/4-0010;do [ ! -f "$p/power/runtime_status" ] ||echo "camera_pm=${p##*/}|$(cat "$p/power/runtime_status")";done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|gpu=$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)"
