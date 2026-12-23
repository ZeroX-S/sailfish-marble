#!/bin/sh
# Query only. No set_mode, no daemon startup and no data-file enumeration.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for cmd in mode_request get_modes get_target_state get_available_modes get_config get_hidden;do
 printf 'query=%s|' "$cmd"
 busctl --system --no-pager --timeout=5 call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded "$cmd" || echo 'unavailable'
done
for path in /etc/usb-moded/60-marble-configfs.ini /etc/usb-moded/dyn-modes/00-marble-official-mtp.ini /usr/lib/systemd/user/buteo-mtp.service;do
 echo "static=$path"; sha256sum "$path"; grep -vE '^([[:space:]]*[;#]|[[:space:]]*$)' "$path" | grep -ivE 'serial|passwd|password|mac[_ -]?addr' || :
done
for name in buteo-mtp-qt5 usb-moded usb-moded-defaults;do
 echo "pkg=$name"
 rpm -q --qf '%{SHA1HEADER}\n' "$name"
 rpm -V --noscripts "$name" || echo "rpm_delta=$name"
done
rpm -ql buteo-mtp-qt5 |grep -vE 'translations|locale'
for p in /sys/kernel/config/usb_gadget/g1/functions/mass_storage.usb0/lun.*/file;do
 [ -e "$p" ] || continue
 if [ -z "$(cat "$p")" ]; then echo 'lun_backing=none'; else echo 'lun_backing=present'; fi
done
printf 'mtp_processes=%s\n' "$(pidof mtp_service |wc -w)"
echo "adbd_processes=$(pidof adbd |wc -w)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
