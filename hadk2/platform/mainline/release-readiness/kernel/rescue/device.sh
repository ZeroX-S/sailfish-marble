#!/bin/sh
# Read-only phone-side bridge facts. Never reset or rebind a UDC.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
echo "kernel=$(uname -r)"
echo "init=$(cat /proc/1/comm)"
echo "root=$(findmnt -rn -o SOURCE,FSTYPE --target /)"
echo "home=$(findmnt -rn -o SOURCE,FSTYPE --target /home)"
for p in /sys/class/block/sda33/{partition,ro} /sys/block/sda/queue/logical_block_size /sys/bus/platform/devices/1d84000.ufshc/clkscale_enable /sys/class/udc/*/state /sys/class/udc/*/current_speed /sys/class/usb_role/*/role;do
 [ ! -f "$p" ] ||echo "attribute=$p|$(cat "$p")"
done
grep -F 'PARTNAME=' /sys/class/block/sda33/uevent
for p in /sys/block/dm-*/dm/name;do
 v=$(cat "$p")
 case "$v" in
 sailfish-root|sailfish-home)
  echo "lv=$v|ro=$(cat "${p%/dm/name}/ro")"
  ls -1 "${p%/dm/name}/slaves" |grep -E '^(dm-[0-9]+|sda[0-9]+)$' || :;;
 esac
done
sha256sum /usr/lib/systemd/systemd
stat -Lc 'systemd_mode=%a' /usr/lib/systemd/systemd
for p in /etc/sailfish-release /usr/lib/systemd/systemd;do
 [ ! -L "$p" ] || exit 7
done
for p in /sys/class/net/*/address;do
 case "${p%/address}" in
 */usb*|*/rndis*|*/eth*) printf 'interface=%s|state=%s\n' "${p%/address}" "$(cat "${p%/address}/operstate")";;
 esac
done
for p in /config/usb_gadget/*/UDC /sys/kernel/config/usb_gadget/*/UDC;do
 [ ! -f "$p" ] ||echo "bound=$(cat "$p")"
done
echo "usb_moded=$(systemctl is-active usb-moded || :)"
echo "ssh=$(systemctl is-active sshd.socket)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
