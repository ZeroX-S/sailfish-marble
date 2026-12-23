#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
systemctl cat dsme.service mce.service
for u in dsme mce systemd-udevd marble-halium-battery marble-halium-camera sensorfwd;do
 echo "unit=$u"
 systemctl show "$u.service" -p ExecMainStartTimestampMonotonic -p ActiveEnterTimestampMonotonic
done
ls -l /sbin/dsme* /usr/sbin/dsme* /usr/lib*/dsme /usr/libexec/dsme* 2>/dev/null|head -40||:
for tool in dbus-daemon dbus-run-session dbus-send gdbus timeout runuser readelf;do command -v "$tool" || :;done
for d in /sys/class/thermal/thermal_zone1 /sys/class/thermal/thermal_zone17 /sys/class/thermal/thermal_zone32;do
 echo "$d=$(cat "$d/type")"
 for f in "$d"/trip*;do [ ! -f "$f" ]||echo "${f##*/}=$(cat "$f" 2>/dev/null||:)";done
done
journalctl -b -k -o short-monotonic --no-pager|grep -Ei 'battery|qcom[-_]battmgr|power_supply |tsens|adc7|watchdog|iris |vpu20_4v'|head -55|cut -c1-190
for f in /sys/class/power_supply/qcom-battmgr-bat /sys/class/thermal/thermal_zone1 /sys/class/thermal/thermal_zone17;do udevadm info --query=property --path="$f"|grep -E '^(USEC_INITIALIZED|DEVPATH|POWER_SUPPLY_TEMP|POWER_SUPPLY_(CHARGE|TEMP).*MAX)='||:;done
for bin in /usr/sbin/mce /usr/lib64/dsme/thermalsensor_generic.so /usr/lib64/dsme/thermalmanager.so /usr/lib64/mce/modules/mempressure.so;do
 echo "binary=$bin"
 sha256sum "$bin"
 if command -v readelf >/dev/null;then readelf --dyn-syms -W "$bin" |grep -E 'memnotify_level_pipe|datapipe_exec_full|datapipe_value|mce_log' |cut -c1-115;fi
done
echo config
grep -EH 'Module|Ambient|ALS|als|Mem|mem|^[[]' /etc/mce/90-marble.ini /etc/mce/10mce.ini 2>/dev/null || :
echo triggers
rpm -qa --qf '[%{NAME}|%{TRANSFILETRIGGERNAME}\n]' 2>/dev/null |grep -E 'firmware|/csd|^jolla-keyboard|/etc/mce|/dsme|/lib64/mce|\|/usr/share$' |head -75||:
echo trigger2
rpm -qa --qf '[%{NAME}|%{FILETRIGGERNAME}\n]' 2>/dev/null |grep -E 'firmware|/csd|^jolla-keyboard|/etc/mce|/dsme|/lib64/mce|\|/usr/share$' |head -75||:
sha256sum /etc/mce/10mce.ini
cat /vendor/etc/thermal-engine.conf
sed -n '1,25p' /vendor/etc/thermald-devices.conf |cut -c1-140
ls -l /dev/video*
grep -E '^qcom_iris |^iris |^videobuf' /proc/modules||:
ls /sys/bus/platform/drivers/*iris* 2>/dev/null||:
