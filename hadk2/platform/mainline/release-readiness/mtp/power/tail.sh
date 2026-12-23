#!/bin/sh
# Append after the project's audio identity and USB state checks.
set -eu
echo "baseline_pid=$(systemctl show usb-moded.service -p MainPID --value)"
echo "restarts=$(systemctl show usb-moded.service -p NRestarts --value)"
echo "db=$(rpm -qa|wc -l)"
echo "tmp_roots=$(find /run -maxdepth 1 -type d \( -name 'marble-board.*' -o -name 'marble-usbcc.*' -o -name 'marble-pair.*' -o -name 'marble-wave11e-probe.*' -o -name 'marble-psy.*' \) |wc -l)"
[ ! -e /usr/libexec/marble-usb/usb_moded ] && [ ! -e /usr/lib/systemd/system/usb-moded.service.d/95-marble-profiles.conf ] ||exit 3
[ ! -e /lib/modules/7.2.8-marble-hadk2 ] && [ ! -L /usr/lib/modules/7.2.8-marble-hadk2 ] || exit 4
sha256sum /proc/"$(pidof usb_moded)"/exe /etc/usb-moded/60-marble-configfs.ini
echo "udc=$(cat /sys/kernel/config/usb_gadget/g1/UDC)"
echo "online=$(cat /sys/class/power_supply/qcom-battmgr-usb/online)"
echo "mounted_ffs=$(grep -c ' functionfs ' /proc/mounts || :)"
echo "test_payload=absent|boot=$(cat /proc/sys/kernel/random/boot_id)"
