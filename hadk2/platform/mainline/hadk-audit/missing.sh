#!/bin/sh
set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo src
for f in /vendor/etc/thermal-engine.conf /vendor/etc/thermal-normal.conf /vendor/etc/thermal-chg-only.conf;do
  echo name="$f";stat -c '%s' "$f"
  head -c 10 "$f" |od -An -tx1
  grep -aEi 'batt|thresholds|shutdown|bms|poweroff' "$f" |tr -cd '[:print:]\n' |head -24 |cut -b1-121
done
echo ssu
ssu-sysinfo --list-hw-features
ls /etc/.*hw-settings* /usr/share/ssu/*hw-settings* /etc/mce/*.ini /etc/mce/*.conf /usr/share/ssu/*/*hw-settings* 2>/dev/null |head -50 || :
echo other
for n in $(rpm -qa --qf '%{NAME}\n'|grep -E '^adaptation-marble-|^libhybris|^droid-config-|^usb-moded$|^ofono$'|sort);do
 rc=0; x=$(rpm -V --noscripts "$n" 2>&1)||rc=$?
 if [ "$rc" -ne 0 ]; then
  echo "rpm=$n|rc=$rc"
  echo "$x"|awk '/\/\._[^/]+$/ {n++;next} /\/home\/|private|ssh_host/ {private++;next} {print} END {if(n)print "dot_underscore="n; if(private)print "omitted="private}'
 fi
done
echo active_modules
cat /proc/modules|grep -E '^(dummy |qcom_wdt|ppp|zram|wl|btusb|hci|ir_|rc_|nfc)'|awk '{print $1,$3,$5}'
echo =deferred
if [ -r /sys/kernel/debug/devices_deferred ]; then echo 'available=yes';cat /sys/kernel/debug/devices_deferred|head -36;else echo 'available=no';fi
echo =pressure
ls -l /dev/mem* /proc/pressure/memory /sys/fs/cgroup/memory/memory.pressure_level 2>/dev/null || :
ls /sys/kernel/debug |grep 'pm\|dma\|binder' |head -20
busctl --system --auto-start=no --timeout=3 introspect com.nokia.mce /com/nokia/mce/request |grep -Ei 'mem|temperature|power_sav|display_status' |head -18
