#!/bin/sh
# Read existing state only. No udev trigger, USB control, role, input or mode writes.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b"
echo "kernel=$(uname -r)"
bb=/usr/libexec/marble-official/busybox
pid=$(pidof usb_moded)
case "$pid" in ''|*[!0-9]*)exit 2;;esac
rpm -q usb-moded
sha256sum "/proc/$pid/exe" /usr/sbin/usb_moded /etc/usb-moded/60-marble-configfs.ini
grep -hE '^[[:space:]]*(charger_tracking|subsystem|path|extcon_tracking|android_tracking)[[:space:]]*=' /etc/usb-moded/*.ini
systemctl show usb-moded.service -p Result -p ActiveState -p MainPID -p NRestarts
for n in 1 2;do
 date -u '+utc=%FT%TZ'
 echo "round=$n"
 for dev in ucsi-source-psy-pmic_glink.ucsi.01 qcom-battmgr-usb;do
  p=/sys/class/power_supply/$dev
  [ -d "$p" ] || { echo "missing=$dev";continue; }
  echo "power_supply=$dev|path=$(readlink -f "$p")"
  grep -E '^POWER_SUPPLY_(NAME|TYPE|REAL_TYPE|ONLINE|PRESENT|USB_TYPE|SCOPE|STATUS)=' "$p/uevent"
  if command -v udevadm >/dev/null;then
   "$bb" timeout 3 udevadm info -q property -p "$p" |grep -E '^(USEC_INITIALIZED|POWER_SUPPLY_(NAME|TYPE|REAL_TYPE|ONLINE|PRESENT|USB_TYPE|SCOPE|STATUS))=' |sed 's/^/udev=/'
  fi
 done
 for f in /sys/class/typec/port0/data_role /sys/class/typec/port0/power_role /sys/class/typec/port0/power_operation_mode /sys/class/typec/port0/orientation /sys/class/udc/a600000.usb/state /sys/class/udc/a600000.usb/current_speed /sys/kernel/config/usb_gadget/g1/UDC /sys/class/power_supply/qcom-battmgr-usb/online /sys/bus/platform/devices/a600000.usb/power/runtime_status;do
  if [ -r "$f" ];then echo "value=$f|$(cat "$f")";fi
 done
 if [ -d /sys/class/typec/port0-partner ];then echo partner=yes;else echo partner=no;fi
 for m in mode_request get_target_state;do
  echo "$m=$(busctl --system --auto-start=no --timeout=2 call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded "$m")"
 done
 for m in get_charger_state get_display_status;do
  echo "$m=$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$m")"
 done
 echo "mode_pid=$(pidof usb_moded)"
 [ "$n" = 2 ]||sleep 2
done
echo "ssh=$(systemctl is-active sshd.socket)"
echo "failed=$(systemctl --failed --no-legend |wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
[ "$b:$pid" = "$(cat /proc/sys/kernel/random/boot_id):$(pidof usb_moded)" ]
