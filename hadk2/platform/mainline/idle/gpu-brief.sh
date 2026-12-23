#!/bin/sh
set -eu
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
d=/sys/kernel/debug/kgsl/kgsl-3d0/ctx
ls -lad "$d"
ls "$d" |head -28
if [ -f "$d/2" ];then head -8 "$d/2"|cut -b1-92;fi
ls /sys/kernel/debug/tracing/options|grep -E 'pid|tgid|sched|cmd'
echo "display=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
for p in /sys/class/kgsl/kgsl/proc/*;do
 [ -d "$p" ]||continue
 id=${p##*/}
 [ ! -e /proc/"$id"/exe ] ||case "$(readlink /proc/"$id"/exe)" in
 /usr/bin/lipstick|/usr/bin/jolla-camera|/usr/bin/maliit-server|/usr/libexec/droid*|/usr/sbin/mce|/usr/bin/aliendalvik*|/usr/bin/sailfish-silica*|/usr/bin/jolla-settings|/usr/bin/jolla-home|/usr/bin/sailfish-background*|/usr/libexec/lipstick*|/usr/bin/voicecall-ui|/usr/bin/sailfish-*|/usr/libexec/marble-*|/vendor/bin/hw/android.hardware.graphics*|/usr/bin/nemo*|/usr/bin/msyncd)
 echo "system_gpu_owner=$(basename "$(readlink /proc/"$id"/exe)")" ;;
 *)echo 'other=1';;
 esac
done
echo "now=$(cut -d' ' -f1 /proc/uptime)"
