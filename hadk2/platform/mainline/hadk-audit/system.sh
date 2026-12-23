#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
printf 'config=';zcat /proc/config.gz|sha256sum
zcat /proc/config.gz |grep -E '^(# )?CONFIG_(WATCHDOG|WATCHDOG_CORE|WATCHDOG_NOWAYOUT|QCOM_WDT|QCOM_WDT.*|MEMNOTIFY|PSI|PSI_DEFAULT_DISABLED|ZRAM|F2FS_FS|CIFS|FUSE_FS|NFS_FS|UDF_FS|BTRFS_FS|CONFIGFS_FS|ANDROID_BINDER_IPC|ANDROID_BINDER_DEVICES|MEMFD_CREATE|SWAP|DEVTMPFS|USB_CONFIGFS_F_FS|USB_CONFIGFS_RNDIS|USB_CONFIGFS_ECM|USB_F_FS|USB_GADGET|SUSPEND|RTC_CLASS|PM_WAKELOCKS|ASHMEM)( |=)'
for f in /dev/binder /dev/hwbinder /dev/vndbinder /dev/watchdog /dev/memnotify /dev/memcg /sys/power/wakeup_count /dev/rtc0 /sys/class/rtc/rtc0/wakealarm /proc/pressure/memory /proc/meminfo /dev/zram0 /dev/lirc0 /dev/radio0 /dev/goodix_fp /dev/kgsl-3d0;do if [ -e "$f" ];then echo "present=$f";else echo "absent=$f";fi;done
echo dsme
rpm -ql dsme|grep -E 'temp|thermal|watch|etc/|example|config'
ls -la /etc/dsme* /etc/thermal* 2>/dev/null || :
find /etc /usr/share/dsme /usr/lib64/dsme -iname '*thermal*' -o -iname '*dsme*.conf' -o -iname '*memnotif*' -o -iname '*mempressure*' 2>/dev/null |head -55
rpm -ql mce|grep -iE 'mem|gover|doubletap' || :
journalctl -b -u dsme.service --no-pager -o cat |grep -iE 'temp|sensor|thermal|watchdog|warning|fail' |head -48 |cut -b1-177
ls /sys/class/watchdog/ /sys/class/leds/ /sys/class/rtc/
for f in /sys/class/thermal/thermal_zone*/type;do echo "$f $(cat "$f")";done|head -60
echo ssu
ssu --help |grep -Ei 'device|model|release|status|flavour|architecture'|head -16
ssu-sysinfo --help 2>&1 |head -70
ls /etc/ssu/board-mappings.d/ |head -18
echo "app_count=$(find /usr/share/applications/ -type f -name '*.desktop' |wc -l)"
echo device-reports
busctl --system --auto-start=no --timeout=4 call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager battery_temperature || :
busctl --system --auto-start=no --timeout=4 call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager thermal_state || :
cat /sys/class/power_supply/qcom-battmgr-bat/temp
