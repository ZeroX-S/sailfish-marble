#!/bin/sh
# Read only public thermal sensor labels and presence. Never change limits or poll rates.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b"
echo "kernel=$(uname -r)"
for z in /sys/class/thermal/thermal_zone*;do
 [ -r "$z/type" ] ||continue
 echo "zone=$(basename "$z")|type=$(cat "$z/type")"
done
for z in /sys/class/hwmon/hwmon*;do
 [ -r "$z/name" ]||continue
 echo "hwmon=$(basename "$z")|name=$(cat "$z/name")"
 for f in "$z"/temp*_label;do
   [ ! -r "$f" ] || echo "thermistor=$(basename "$f")|label=$(cat "$f")"
 done
done
for z in /sys/bus/iio/devices/iio:device*;do
 [ -r "$z/name" ]||continue
 echo "iio=$(basename "$z")|name=$(cat "$z/name")"
 for f in "$z"/in_temp*_label "$z"/in_voltage*_label;do
   [ ! -r "$f" ] || echo "iio_label=$(basename "$f")|label=$(cat "$f")"
 done
done
for sub in /vendor/etc /var/lib/marble-halium/partitions/vendor/etc;do
 for path in "$sub"/thermal-engine.conf "$sub"/thermal-normal.conf "$sub"/thermal-phone.conf "$sub"/thermal-chg-only.conf;do
  [ -f "$path" ] && [ ! -L "$path" ] ||continue
  sha256sum "$path"
  # Names only. Do not treat the vendor policy as mainline tuning data.
  grep -aEio '([a-z0-9_-]*((skin|quiet|shell|surface|back|front|case|board|battery|msm|pa|xo)[_-]?therm(istor)?|skin|virtual[_-]sensor|surface)[a-z0-9_-]*)' "$path" |sort -u|head -20|cut -c1-64 || :
 done
done
echo "mce=$(pidof mce)"
echo "dsme=$(pidof dsme-server)"
for m in get_thermal_state estimate_surface_temperature battery_temperature core_temperature;do
 echo "$m=$(busctl --system --timeout=2 --auto-start=no call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager "$m")"
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
[ "$b" = "$(cat /proc/sys/kernel/random/boot_id)" ]
