#!/bin/sh
# No ADC conversion, service change or thermal control write.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b"
echo "kernel=$(uname -r)"
echo 'e9c165df217b9719d148e11ac2670eeb022e90636ee5e205fa4540c361b560b6  /vendor/etc/thermal-chg-only.conf'|sha256sum -c -
awk 'tolower($1) ~ /^(sensors?|algo_type|virtual_sensor|sensor_list)$/ && $0 ~ /(quiet_therm|pa_therm|VIRTUAL|virtual|xo_therm)/ {print "reference=" $0}' /vendor/etc/thermal-chg-only.conf|cut -c1-160|head -20
base=/proc/device-tree/soc@0/spmi@c400000/pmic@0
for name in adc@3100 adc-tm@3400;do
 node=$base/$name
 [ -d "$node" ] || continue
 label=$(tr '\000' ' ' <"$node/compatible")
 if [ -f "$node/status" ];then enabled=$(tr -d '\000' <"$node/status");else enabled=default;fi
 echo "device_tree=$name|compat=$label|status=$enabled|channels=$(find "$node" -mindepth 1 -maxdepth 1 -type d|wc -l)"
done
for sid in 0 1 3 4;do
 p=/proc/device-tree/soc@0/spmi@c400000/pmic@$sid
 echo "pmic=$sid|compat=$(tr '\000' ' ' <"$p/compatible")"
done
for mod in qcom_spmi_adc5 qcom_vadc_common qcom_spmi_adc_tm5;do
 [ ! -d /sys/module/$mod ] || echo "loaded=$mod"
done
for path in /sys/bus/platform/devices/*adc*;do
 [ -d "$path" ] ||continue
 echo "platform=$(basename "$path")|driver=$(basename "$(readlink "$path/driver" || echo unbound)")"
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
[ "$b" = "$(cat /proc/sys/kernel/random/boot_id)" ]
