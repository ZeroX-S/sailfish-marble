#!/bin/sh
# Existing startup boundaries only. Do not look up a HAL instance or a fix.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible | grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
p=$(lxc-info -n android -pH)
[ "$(cat "/proc/$p/comm")" = init ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$p"
root=/proc/$p/root
for f in /system/bin/hwservicemanager /system/bin/servicemanager /system/bin/lshal /system/bin/sh /vendor/bin/hw/android.hardware.health@2.1-service /vendor/etc/init/android.hardware.health@2.1-service.rc /vendor/etc/init/hwservicemanager.rc /vendor/etc/init/minidump.rc /vendor/etc/init/vendor_flash_recovery.rc /system/etc/init/hwservicemanager.rc /system/etc/init/servicemanager.rc;do
 [ -f "$root$f" ] && [ ! -L "$root$f" ] ||continue
 sha256sum "$root$f"
 case "$f" in *servicemanager.rc|*health@2.1-service.rc) grep -E '^(service | +user | +group | +capabilities | +file | +class | +interface | +socket )' "$root$f" ||:;;esac
done
for file in "$root"/vendor/lib64/hw/android.hardware.health*.so "$root"/vendor/etc/vintf/manifest/*health* "$root"/system/lib64/android.hardware.health*.so;do
 [ -e "$file" ] && sha256sum "$file" ||:
done
for path in "$root"/system "$root"/system_ext "$root"/apex "$root"/linkerconfig "$root"/vendor "$root"/dev/__properties__ "$root"/system/bin/linker64;do
 [ ! -e "$path" ] ||ls -ld "$path"
done
awk '$5~/^\/(system|linkerconfig|apex|vendor|dev\/__properties__)(\/|$)/ {print "mount="$5}' /proc/"$p"/mountinfo|head -36
for path in /dev/binder /dev/hwbinder /dev/vndbinder "$root/dev/hwbinder";do
 stat -Lc 'major_minor=%t:%T|fs=%d|inode=%i' "$path"
done
echo "battery"
for path in /sys/class/power_supply/*;do
 echo "supply=$(basename "$path")|type=$(cat "$path/type")"
 if [ -r "$path/capacity" ];then
  for f in status capacity health present charge_type current_now voltage_now temp technology cycle_count charge_full charge_full_design charge_counter;do
   [ ! -f "$path/$f" ] ||printf '%s=%s\n' "$f" "$(cat "$path/$f")"
  done
 elif [ -f "$path/online" ];then echo "online=$(cat "$path/online")";fi
done
echo "control_paths"
for x in /usr/sbin/capsh /usr/bin/setpriv /usr/bin/unshare /sbin/binderfs /usr/bin/lxc-info;do [ ! -x "$x" ] ||echo "tool=$x";done
[ ! -e "$root/dev/kmsg" ] && echo 'kmsg=absent'
grep -E '^(Uid|Gid|NoNewPrivs|Seccomp):' "/proc/$p/status"
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
