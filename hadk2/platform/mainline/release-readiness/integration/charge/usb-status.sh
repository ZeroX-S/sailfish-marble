#!/bin/sh
# Current data role and external power are separate measurements.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b"
echo "kernel=$(uname -r)"
systemctl show usb-moded -p ActiveState -p MainPID -p Result -p NRestarts
echo "ssh=$(systemctl is-active sshd.socket)"
for p in /sys/class/udc/*/state /sys/class/udc/*/current_speed /sys/class/usb_role/*/role /sys/kernel/config/usb_gadget/*/UDC /sys/class/power_supply/qcom-battmgr-usb/online /sys/class/power_supply/qcom-battmgr-usb/usb_type;do
 [ ! -r "$p" ] || echo "attribute=$p|$(cat "$p")"
done
for f in mode_request get_target_state get_modes;do
 echo "$f=$(busctl --auto-start=no --timeout=3 --system call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded "$f")"
done
for p in /sys/kernel/config/usb_gadget/g1/configs/*/*;do
 [ ! -L "$p" ] || echo "function=${p##*/}"
done
for name in mtp_service adbd;do echo "process=$name|count=$(pidof "$name"|wc -w)";done
echo "mounted_mtp=$(grep -c ' functionfs ' /proc/mounts || :)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
[ "$b" = "$(cat /proc/sys/kernel/random/boot_id)" ]
