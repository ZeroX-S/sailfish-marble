#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
cat /sys/class/backlight/ae94000.dsi.0/bl_power
rpm -ql adaptation-marble-halium-sensors |grep -E '/bin/|probe-qt|qt-sensor|\.conf$' |head -24
find /run/marble* /usr/libexec /usr/share/marble-halium/ -maxdepth 5 -iname '*sensor*' -type f 2>/dev/null|grep -Ei 'app|status|probe|test|readback|conf'|head -24
grep -E '(^\[|^adaptor|^type|sensor)' /etc/sensorfw/sensord.conf 2>/dev/null |head -23 || :
for unit in sensorfwd.service marble-halium-sensor-hal.service marble-halium-sensor-registry.service marble-halium-camera.service marble-halium-torch.service;do
 systemctl show "$unit" -p Id -p MainPID -p Result -p ActiveState
done
find /sys/bus/iio/devices /sys/class/leds/ -maxdepth 1 -name '*:*' 2>/dev/null
busctl --system --timeout=4 --auto-start=no introspect com.nokia.SensorService /SensorManager |head -38 || :
echo interfaces
busctl --system --timeout=3 --auto-start=no call com.nokia.SensorService /SensorManager local.SensorManager availableSensorPlugins || :
cat /etc/xdg/QtProject/Sensors.conf
for f in /sys/class/net/wlan0/operstate /sys/class/bluetooth/hci0/name /sys/class/backlight/ae94000.dsi.0/max_brightness /sys/class/leds/white:flash/max_brightness /run/marble-halium-camera/sensors;do [ ! -f "$f" ] || echo "$f=$(cat "$f")";done
for n in /ril_0 /ril_1; do
 for api in SimManager NetworkRegistration ConnectionManager; do
  printf 'cell=%s|api=%s|' "$n" "$api"
  busctl --system --timeout=3 --auto-start=no call org.ofono "$n" "org.ofono.$api" GetProperties 2>/dev/null |grep -Eo '"(Present|Attached|Powered|Status|Technology|Strength)" ([a-z] )?("[a-z0-9_-]+"|true|false|[0-9]+)'|tr '\n' '|'
  echo
 done
done
echo =hw
ls -d /sys/class/rfkill/* /sys/class/nfc/* /sys/class/bluetooth/* 2>/dev/null || :
busctl --system --timeout=3 --auto-start=no get-property org.bluez /org/bluez/hci0 org.bluez.Adapter1 Powered || :
busctl --system --timeout=3 --auto-start=no call org.sailfishos.nfc.daemon / org.sailfishos.nfc.Daemon GetAdapters || :
busctl --system --timeout=3 --auto-start=no call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded mode_request || :
rpm -qa|grep -iE 'usb-moded|nfc|bluez|fingerprint|gralloc|powerkey|modem|thermal' |sort
