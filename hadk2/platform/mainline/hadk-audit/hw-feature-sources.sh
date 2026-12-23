#!/bin/sh
set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
echo 'SSU source evidence'
for f in /sys/class/net/wlan0/operstate /sys/class/backlight/ae94000.dsi.0/max_brightness /sys/class/leds/white:flash/max_brightness /run/marble-halium-camera/sensors;do [ -r "$f" ];echo "$f=$(cat "$f")";done
for x in /sys/class/input/event*/device/name;do cat "$x";done
ls -d /sys/class/bluetooth/hci0 /sys/class/drm/card1-DSI-1
grep -F '1080x2400' /sys/class/drm/card1-DSI-1/modes
ls /sys/class/nfc 2>/dev/null||:
echo 'NFC'
busctl --system --auto-start=no --timeout=3 call org.sailfishos.nfc.daemon / org.sailfishos.nfc.Daemon GetAdapters
for i in /ril_0 /ril_1; do
  for n in SimManager ConnectionManager NetworkRegistration;do
   busctl --system --timeout=3 --auto-start=no call org.ofono "$i" org.ofono.$n GetProperties 2>/dev/null |grep -Eo '"(Present|Attached|Powered|Status|Technology)" ([a-z] )?("[a-z0-9_-]+"|true|false|[0-9]+)' |head -4
  done
done
ssu-sysinfo -f;ssu-sysinfo -k
systemctl is-active usb-moded.service connman.service ofono.service bluetooth.service nfcd.service
ls -ld /sys/class/backlight/ae94000.dsi.0
echo 'firmware'
modinfo -F firmware qcom_iris |head -10 || :
ls -l /sys/bus/platform/devices/aa00000.video-codec/driver
systemctl show marble-halium-camera.service -p MainPID -p ActiveState
grep -Ei '^(.*[[:space:]])?(Iris|qcom_iris|iris)' /proc/modules|head -3 |cut -d' ' -f1-4
ls -l /usr/bin/csd /usr/share/csd/settings.d/ 2>/dev/null||:
echo 'apps'
find /usr/share/applications -name '*.desktop'|wc -l
rpm -qa --qf '%{NAME}\n'|grep -E 'jolla-(calculator|camera|calendar|clock|settings|contacts|messages|email|gallery|mediaplayer|notes)|browser|sailfish-.*(weather|tutorial|filemanager)|voicecall-ui|store-client|fingerterm'|sort
