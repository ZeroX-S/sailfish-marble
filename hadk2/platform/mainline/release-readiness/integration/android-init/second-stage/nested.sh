#!/bin/sh
set -eu
export LC_ALL=C
base=/var/lib/marble-halium/partitions
[ "$(lxc-info -n android -pH)" = 1445 ]
[ "$(readlink -f "$base")" = "$base" ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for k in system vendor odm;do
 [ -d "$base/$k" ] && [ ! -L "$base/$k" ]
 echo "donor=$k|filesystem=$(findmnt -nr -o FSTYPE --target "$base/$k")|target=$(findmnt -nr -o TARGET --target "$base/$k")"
 awk -v p="$base/$k/" 'index($5,p)==1 {print "mount="substr($5,length(p)+1)"|type="$(NF-2)"|options="$6}' /proc/self/mountinfo |head -24
done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
