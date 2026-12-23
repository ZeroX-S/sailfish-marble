#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
head -5 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible |head -5
uname -rm
cat /proc/uptime
rpm -qa |grep -Ei 'hybris|droid[-a-z]*-|halium|marble|^csd[-_]|sensorfw|^mce-|^dsme-|^ssu-|^usb-moded|sailjail|mtp|zram'|sort
echo common
for p in ssu ssu-sysinfo csd quotaon lxc-info readelf objdump ldd python3;do command -v "$p" || :;done
ls -l /dev/{binder,hwbinder,vndbinder} /dev/watchdog* /dev/zram* /proc/config.gz 2>/dev/null||:
ls /etc/mce/*memnot* /etc/dsme/*thermal* /etc/dsme/*watch* /etc/ssu/board-mappings.d/*marble* 2>/dev/null||:
cat /proc/swaps
ls -d /usr/lib64/*hybris* /usr/libexec/*hybris* /usr/lib64/lib*hardware* /etc/*hybris* /usr/bin/test_*|head -100
systemctl --failed --no-legend --no-pager |head -18
journalctl --no-pager -b -o cat |grep -Ei '(^dsme.*watchdog|watchdog.*dsme|watchdog.*kick|dsme.*wd0|/dev/watchdog|memnotif|mempressure|memavailable|thermal.*(failed|error|unavailable))'|grep -vi '/home/' |head -36|cut -c1-180
busctl --system --auto-start=no --timeout=4 call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager battery_temperature || :
for f in /sys/power/state /sys/power/mem_sleep /sys/power/suspend_stats/success /sys/power/suspend_stats/fail /sys/class/power_supply/qcom-battmgr-bat/temp /sys/class/backlight/ae94000.dsi.0/bl_power;do [ ! -r "$f" ] || echo "$f=$(cat "$f")"; done
for n in 4-000c 4-0010;do echo "$n=$(cat "/sys/bus/i2c/devices/$n/power/runtime_status")";done
for p in maliit-server lipstick jolla-camera pulseaudio;do echo "$p=$(pidof "$p"||echo off)";done
lxc-info -n android -sH
head -12 /proc/swaps
cat /sys/module/snd_soc_aw88261/version
/usr/libexec/marble-official/ab/marble-ab-mark-successful --check
