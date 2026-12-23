#!/bin/sh
# NO /dev/watchdog opens, writes, service changes or hypervisor requests.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
tr '\0' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
for f in /sys/bus/platform/devices/gunyah-wdt /sys/bus/platform/drivers/gunyah-wdt /sys/bus/platform/drivers/qcom_wdt /sys/bus/platform/drivers/qcom_scm /sys/hypervisor /dev/watchdog /dev/watchdog0;do if [ -e "$f" ];then echo "present=$f";else echo "absent=$f";fi;done
for p in /sys/class/watchdog/* /sys/hypervisor/* /sys/bus/platform/devices/*wdt* /sys/bus/platform/devices/*gunyah* /sys/bus/platform/devices/*scm*;do
 [ -e "$p" ]||continue
 echo "found=$p"
 [ ! -r "$p/modalias" ]||cat "$p/modalias"
 if [ -L "$p/driver" ];then readlink "$p/driver";fi
done
for p in /proc/device-tree/psci /proc/device-tree/firmware/psci /proc/device-tree/hypervisor;do
 [ -d "$p" ]||continue
 echo "dt=$p"
 for f in compatible method; do [ ! -e "$p/$f" ] ||tr '\000' '\n' < "$p/$f";done
done
find /sys/firmware/devicetree/base -type d |grep -iE 'watchdog|wdt@|gunyah|/psci$'|head -17 || :
for f in /sys/hypervisor/type /sys/hypervisor/uuid /sys/firmware/arm_smccc/* /sys/devices/soc0/machine /sys/devices/soc0/soc_id;do
 if [ -f "$f" ] && [ -r "$f" ];then echo "feature=$f|value=$(cat "$f")";fi
done
journalctl -b -k --no-pager -o cat|grep -iE 'gunyah|smccc|psci:|watchdog|qcom_scm'|tail -17|cut -c1-136||:
tr '\0' '\n' </proc/device-tree/compatible |head -5
pid=$(pidof dsme)
echo "dsme_watchdogs=$(ls -l "/proc/$pid/fd" |grep -Ec '/dev/(watchdog|twl4030_wdt)'||:)"
systemctl show -p RuntimeWatchdogUSec 2>/dev/null || :
