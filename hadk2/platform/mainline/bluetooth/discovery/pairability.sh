#!/bin/sh
# Restore only the prior, non-pairable state after an off->on->off trial.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
b=$(cat /proc/sys/kernel/random/boot_id)
[ "$b" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ] && [ "$(pidof bluetoothd)" = 4698 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
db(){ busctl --system --auto-start=no --no-pager --timeout=3 "$@"; }
bz(){ db get-property org.bluez /org/bluez/hci0 org.bluez.Adapter1 "$1"; }
inactive(){
 [ "$(cat /sys/class/rfkill/rfkill1/type):$(cat /sys/class/rfkill/rfkill1/soft)" = bluetooth:1 ] &&
 [ "$(bz Powered)" = 'b false' ] && [ "$(bz Discovering)" = 'b false' ] && [ "$(bz Discoverable)" = 'b false' ] &&
 [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] &&
 db call net.connman /net/connman/technology/bluetooth net.connman.Technology GetProperties |grep -Fq '"Powered" b false'
}
inactive ||exit 40
echo "boot=$b|powered=0|pairable=$(bz Pairable)"
if [ "$(bz Pairable)" = 'b true' ];then
 /usr/libexec/marble-official/busybox timeout -k 1 5 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C busctl --system --no-pager --auto-start=no --timeout=3 set-property org.bluez /org/bluez/hci0 org.bluez.Adapter1 Pairable b false
fi
sleep .4
inactive && [ "$(bz Pairable)" = 'b false' ] ||exit 41
echo "restored_pairable=0|end=$(cat /proc/sys/kernel/random/boot_id)|screen=4|powered=0"
