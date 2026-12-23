#!/bin/sh
# Get resource limits, tool availability and OS metadata only.
set -eu
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
echo "kernel=$(uname -r)"
for bin in rpm2cpio cpio bsdtar tar capsh gzip xz zstd taskset nice unshare timeout runuser gcc cc ld capsh base64 busybox;do command -v "$bin" || :;done
bb=/usr/libexec/marble-official/busybox
"$bb" --list|grep -E '^(tar|taskset|cpio|zstd|nice|xzcat|base64|setuidgid|chpst|gzip|sh|timeout|sha256sum|rpm2cpio)$'
grep -E 'MemAvailable:|MemTotal:' /proc/meminfo
grep Cpus_allowed_list /proc/self/status
df -Pk /run
findmnt -n -o SOURCE,FSTYPE,OPTIONS --mountpoint /run
for path in /sys/class/power_supply/qcom-battmgr-bat/temp /sys/class/power_supply/qcom-battmgr-bat/capacity /sys/class/power_supply/qcom-battmgr-usb/online /sys/class/backlight/ae94000.dsi.0/bl_power;do echo "$path=$(cat "$path")";done
echo "tmp_remaining=$(find /run -maxdepth 1 -name 'marble-psy.*'|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
