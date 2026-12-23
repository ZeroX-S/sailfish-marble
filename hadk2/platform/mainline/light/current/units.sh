#!/bin/sh
# Existing activation and future unit selection. No start, stop or reload.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
[ "$(rpm -q --qf '%{SHA1HEADER}' adaptation-marble-mce-display)" = 2c2c89528272bbe6ed9bf48c037e1128f34931c7 ]
for u in mce dsme sensorfwd lipstick usb_moded;do
 p=$(pidof "$u");echo "$u=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
done
systemctl show mce.service -p NeedDaemonReload -p NRestarts -p ActiveState -p MainPID -p FailureAction -p CanReload -p DropInPaths -p Restart -p FragmentPath
for f in /usr/lib/systemd/system/mce.service /etc/systemd/system/mce.service /usr/lib/systemd/system/mce.service.d/*.conf /run/systemd/system/mce.service.d/*.conf /etc/systemd/system/mce.service.d/*.conf;do
 [ -e "$f" ] ||continue
 echo "disk=$f"
 sha256sum "$f"
 grep -E '^(ExecStart=|Bind(ReadOnly)?Paths=|FailureAction=|Restart=|OnFailure=)' "$f" |cut -c1-186 ||:
done
echo "current_display=$(sha256sum /proc/335/root/usr/lib64/mce/modules/display.so|cut -c1-64)"
echo "disk_display=$(sha256sum /usr/lib64/marble-als/display.so|cut -c1-64)"

for who in / /home /run;do echo "fs=$who|type=$(findmnt -nro FSTYPE --target "$who")|free_kib=$(df -Pk "$who"|awk 'END{print $4}')";done
echo "wireless=$(cat /sys/class/net/wlan0/carrier)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|failed=$(systemctl --no-legend --failed|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
