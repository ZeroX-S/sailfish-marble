#!/bin/sh
# Only mounted package inputs, OS facts, kernel features and resource bounds.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)|board=marble"
rpm -q --qf 'rpm=%{NEVRA}|%{SHA1HEADER}\n' rpm systemd glibc busybox libcap adaptation-marble-native-aw88263s adaptation-marble-dsme-temperature
rpm --eval '%{_db_backend}'
for c in rpm2cpio unshare setpriv timeout capsh cpio sha256sum chroot getcap taskset;do command -v "$c" ||:;done
for k in memory.current memory.max memory.swap.max cgroup.controllers;do
 f=/sys/fs/cgroup/$k
 if [ -f "$f" ];then echo "$k=$(cat "$f")";fi
done
stat -f -c 'fs=%n|type=%T|available=%a|size=%S|inodes=%d' /run
for k in status temp capacity;do echo "battery_$k=$(cat "/sys/class/power_supply/qcom-battmgr-bat/$k")";done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
grep -E '^MemTotal|^MemAvailable|^Shmem:|^Swap' /proc/meminfo
cat /proc/self/cgroup
grep -E '^Cap(Eff|Bnd)|Cpus_allowed_list' /proc/self/status
for n in system vendor odm;do
 p=/var/lib/marble-halium/partitions/$n
 echo "part=$n|dir=$(readlink -f "$p")|fs=$(findmnt -nr -o FSTYPE --target "$p")"
done
m=/var/lib/marble-halium/partitions/vendor/firmware/vpu20_4v.mbn
[ -f "$m" ] && [ ! -L "$m" ] && sha256sum "$m"
sha256sum /usr/libexec/marble-official/busybox
for f in /run/marble-img9.* /run/mbl-rpm9.* /run/mbl-clean9.* /marble-trial9;do [ ! -e "$f" ] && [ ! -L "$f" ] ||exit 7;done
echo "android=$(lxc-info -n android -pH)"
for name in lipstick pulseaudio mce dsme-server sensorfwd systemd-journald usb_moded;do
 p=$(pidof "$name")
 echo "process=$name|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
done
date -u +%FT%TZ
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
