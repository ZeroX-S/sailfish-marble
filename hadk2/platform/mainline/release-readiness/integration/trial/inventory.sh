#!/bin/sh
# Existing kernel metadata only. Never open the partitions, LVM or any
# slot-control interface. Includes no account or home directory content.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot|os=5.3.0.26|kernel=$(uname -r)|board=marble"
date -u +%FT%TZ
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temperature=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
rpm -q adaptation-marble-native-aw88263s adaptation-marble-dsme-temperature
for comm in systemd-journald mce dsme-server sensorfwd usb_moded pulseaudio lipstick;do
 pid=$(pidof "$comm")
 echo "process=$comm|pid=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)"
done
echo "android=$(lxc-info -n android -pH)|state=$(lxc-info -n android -sH)"
for name in userdata boot_a boot_b;do
 link=$(readlink -f "/dev/disk/by-partlabel/$name")
 node=/sys/class/block/${link##*/}
 grep -Fxq "PARTNAME=$name" "$node/uevent"
 block=$(readlink -f "$node")
 echo "part=$name|name=${link##*/}|start=$(cat "$node/start")|sectors=$(cat "$node/size")|logical=$(cat "${block%/*}/queue/logical_block_size")"
done
for node in /sys/class/block/dm-*;do
 [ -e "$node/slaves/sda33" ] ||continue
 n=$(cat "$node/dm/name")
 case "$n" in sailfish-root|sailfish-home|sailfish-previous|sailfish-trial9) ;; *)n=other;;esac
 echo "lv=$n|node=${node##*/}|slaves=$(ls "$node/slaves"|wc -l)|sectors=$(cat "$node/size")|ro=$(cat "$node/ro")"
done
awk '$5=="/" || $5=="/home" {print "mount="$5"|dev="$3"|type="$(NF-2)"|source="$(NF-1)}' /proc/self/mountinfo
for name in lvm vgs lvs;do command -v "$name" ||:;done
echo "policy_paths=$(for file in /usr/share/marble-init-policy /run/marble-halium/hardware-policy /run/marble-trial* /run/mbl-pair9.*;do if [ -e "$file" ] || [ -L "$file" ];then echo found;fi;done |wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
[ "$boot" = "$(cat /proc/sys/kernel/random/boot_id)" ]
