#!/bin/sh
# Only hardware status, display transitions and temp directory counts.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b"
date -u '+utc=%FT%TZ'
for method in get_display_status get_charger_state;do
 echo "$method=$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$method")"
done
for m in mode_request get_target_state;do
 echo "$m=$(busctl --system --auto-start=no --timeout=2 call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded "$m")"
done
for p in /sys/class/backlight/ae94000.dsi.0/bl_power /sys/class/power_supply/qcom-battmgr-bat/temp /sys/class/udc/a600000.usb/state /sys/class/typec/port0/data_role /sys/class/typec/port0/power_role;do
 echo "$p=$(cat "$p")"
done
echo "usb_pid=$(pidof usb_moded)"
echo "tmp_dirs=$(find /run -maxdepth 1 -type d \( -name 'marble-psy.*' -o -name 'marble-usbcc.*' -o -name 'marble-wave11e-probe.*' \)|wc -l)"
echo "ssh=$(systemctl is-active sshd.socket)"
echo "failed=$(systemctl --failed --no-legend|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
[ "$b" = "$(cat /proc/sys/kernel/random/boot_id)" ]
