#!/bin/sh
# Non-invasive inventory, no HAL init/activate, no Android UI or display writes.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for u in sensorfwd marble-halium-sensor-hal marble-halium-sensor-registry mce dsme;do
 printf 'service=%s|' "$u"
 systemctl show "$u" -p MainPID -p NRestarts -p ActiveState -p Result|tr '\n' '|'
 echo
done
p=$(pidof sensorfwd)
h=$(systemctl show marble-halium-sensor-hal.service -p MainPID --value)
for f in /proc/"$p"/exe /usr/lib64/sensord-qt5/libalssensor-qt5.so /usr/lib64/sensord-qt5/libhybrisalsadaptor-qt5.so /usr/lib64/libhybrissensorfw-qt5.so.1 /proc/"$h"/exe;do
 [ -e "$f" ] || continue
 readlink -f "$f"
 sha256sum "$f"
done
awk '$6 ~ /\/(lib[A-Za-z._0-9-]*[sS]ensor|libssc|.*[lL]ight|.*[aA][lL][sS][aA]dapt)/ {print $6}' /proc/"$h"/maps |sort -u
rpm -qa|grep -E '(^lib(s[sS]c|qmi|qrtr|mbim|protobuf-c|glib)|sensorfw|qt5-qt[sS]ensors)'|sort
for f in /sys/class/backlight/*/bl_power /sys/class/backlight/*/brightness /sys/class/remoteproc/*/name;do echo "$f=$(cat "$f")";done
reg=/run/marble-halium-sensor-registry/root/registry/sensors
find "$reg" -type f |grep -iE 'lux|ambient|light|tcs37|stk33|proximity|als(_|\.|$)|ltr5|tmd3|apds|stk3'|cut -b67-160 |head -66
for f in "$reg"/config/*370* "$reg"/config/*[lL]ight*;do [ ! -f "$f" ]||{ echo "reg=$f";wc -c "$f"; };done
for f in /vendor/etc/sensors/*.conf /vendor/etc/sensors/*.xml /vendor/etc/sensors/*[lL]ight* /vendor/etc/sensors/*[lL]ist* /vendor/etc/sensors/registry/*;do [ ! -f "$f" ]||echo "hal=$f";done
journalctl -b -u sensorfwd --no-pager -o cat |grep -iE 'als|light|active\(5|delay\(5|unable to|binder.*(err|fail)' |tail -36|cut -b1-170
for v in lux getAvailableIntervals interval;do printf "$v=";busctl --system --timeout=2 --auto-start=no call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor "$v" || :;done
ls -l /usr/lib64/libqrtr* /usr/lib64/libqmi* /usr/lib64/libssc* 2>/dev/null||:
grep -Ei '^(\w+.*als|\w+.*sensor)' /etc/mce/90-marble.ini /etc/mce/20als-defaults.ini|head -10 ||:
