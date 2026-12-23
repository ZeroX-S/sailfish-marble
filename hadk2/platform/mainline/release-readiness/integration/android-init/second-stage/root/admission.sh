#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(lxc-info -n android -pH)" = 1445 ]
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
for k in bsdtar tar zstd gzip cpio find setfattr python3 curl mkfs.ext4;do
 p=$(command -v "$k" ||:)
 [ -z "$p" ] ||echo "tool=$k|path=$(readlink -f "$p")"
done
rpm -q --qf '%{NEVRA}|%{SHA1HEADER}\n' libarchive libzstd openssl-libs glibc libcap
for k in /usr/lib64/libarchive.so.13 /usr/lib64/libcrypto.so.3 /usr/lib64/libzstd.so.1;do
 if [ -e "$k" ];then sha256sum "$k";fi
done
rpm -ql libarchive |grep '/bin/\|libarchive.so'|head -6
grep -E '^(MemAvailable|MemFree|Shmem|SwapFree)' /proc/meminfo
df -Pk /run|tail -1
echo "power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)|capacity=$(cat /sys/class/power_supply/qcom-battmgr-bat/capacity)"
grep -E '^CapEff|^Cpus_allowed_list' /proc/self/status
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
