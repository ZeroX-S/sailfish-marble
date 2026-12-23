#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
b=$(cat /proc/sys/kernel/random/boot_id);echo "boot=$b"
echo 'user and system'
owner(){ runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"; }
echo "system_failures=$(systemctl --failed --no-legend --no-pager|wc -l)"
owner systemctl --user --failed --no-legend --no-pager |awk '{print $1,$2,$3,$4}'|head -10
echo 'Power and alarms'
for method in get_memory_level get_battery_level get_battery_status get_display_status get_charger_state get_keypad_input_policy;do
 printf 'mce=%s|' "$method"; busctl --system --timeout=3 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$method" || :
done
for f in /sys/class/power_supply/qcom-battmgr-bat/temp /sys/class/power_supply/qcom-battmgr-bat/capacity /sys/class/power_supply/qcom-battmgr-bat/status /sys/class/rtc/rtc0/device/power/wakeup /sys/power/suspend_stats/success /sys/power/suspend_stats/fail;do echo "$f=$(cat "$f")";done
for i in /sys/devices/system/cpu/cpufreq/policy*;do
 echo "${i##*/} $(cat "$i/scaling_governor") current=$(cat "$i/scaling_cur_freq") min=$(cat "$i/scaling_min_freq") max=$(cat "$i/scaling_max_freq")"
done
ls -la /dev/rtc* /dev/alarm /dev/watchdog* /dev/memnotify 2>/dev/null||:
ls -l /dev/iphb /run/iphb* /run/dsme/* 2>/dev/null |head -18||:
for u in timed.service dsme.service mce.service usb-moded.service bluetooth.service marble-dt2w.service marble-ir.service marble-halium-wlan-station.service;do printf 'unit=%s|' "$u";systemctl show "$u" -p LoadState -p ActiveState -p SubState -p Result -p NRestarts |tr '\n' '|'; echo;done
for p in /sys/fs/cgroup/memory/memory.usage_in_bytes /sys/fs/cgroup/memory/cgroup.event_control /dev/memnotify /proc/pressure/memory;do [ ! -r "$p" ] && echo "$p=absent" || echo "$p=readable";done
echo 'USB'
for f in /sys/kernel/config/usb_gadget/*/UDC /config/usb_gadget/*/UDC;do [ ! -r "$f" ] || echo "udc=$f|$(cat "$f")";done
ls /sys/class/udc/
for x in /sys/kernel/config/usb_gadget/*/configs/*/*;do if [ -L "$x" ];then printf 'function=%s\n' "$(basename "$(readlink "$x")")";fi;done
busctl --system --auto-start=no --timeout=3 call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded mode_request || :
grep -Ei 'usb|gadget|configfs' /run/marble-hwc2-prepare/android.conf|grep -ivE 'serial|macaddr|addr='|head -12 || :
for f in /usr/libexec/marble-official/*usb* /etc/usb-moded /var/lib/usb-moded;do [ ! -e "$f" ] || echo present="$f";done
echo 'filesystems'
cat /proc/filesystems |awk '{print $NF}'|grep -Ei '^(bt[r]fs|udf|iso9660|f2fs|ext4|ntfs3|fuse|exfat|nfs|nfs4|cifs|vfat|overlay|binder)$'
findmnt -n -o TARGET,FSTYPE,OPTIONS --mountpoint /
findmnt -n -o TARGET,FSTYPE,OPTIONS --mountpoint /home
quotaon -pu /home || :
for f in /sys/fs/ext4/*/errors_count;do echo "$f=$(cat "$f")";done
echo 'runtime'
rpm -qa --qf '%{NAME}\n'|grep -Ei '^(csd|.*-csd|sailfish.*(diagnos|test|check|update)|.*-update-ui|.*zram|.*timed|.*-bme|.*memnot.*|.*mempress.*|.*usb-moded.*|.*thermal.*|.*watchdog.*|.*iphb.*|.*device.*lock.*)$'|sort
printf 'installed_kernel_modules=';find /lib/modules/7.2.8 -name '*.ko' -type f|wc -l
echo 'module_rpm_paths'
rpm -qa --qf '[%{FILENAMES}\n]'|awk '/^\/lib\/modules\/7\.2\.8\/.*\.ko$/{c++} END{print "rpm_owned_ko_in_release_tree=" c+0}'
cat /sys/module/snd_soc_aw88261/version
[ "$b" = "$(cat /proc/sys/kernel/random/boot_id)" ]
