#!/bin/sh
# Report available space on the OS root, never walk user data or request a rescan.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
df -Pk / /run
stat -f -c 'space=%n|kind=%T|blocks=%b|available=%a|block=%S|inodes=%d' / /run
grep -E 'MemAvailable|MemTotal|SwapTotal' /proc/meminfo
grep -E '[[:space:]](ext4|overlay|squashfs|erofs|tmpfs)$' /proc/filesystems
[ ! -e /marble-trial9 ] && [ ! -L /marble-trial9 ] && echo 'trial_directory=absent'
if [ -r /proc/config.gz ];then zcat /proc/config.gz |grep -E 'CONFIG_(OVERLAY_FS|BLK_DEV_LOOP|EXT4_FS|TMPFS|SQUASHFS|EROFS_FS)=';fi
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
