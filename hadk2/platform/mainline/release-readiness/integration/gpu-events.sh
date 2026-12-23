#!/bin/sh
# Kernel messages only. Do not start a client, change power state or enable IRQ traces.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "uptime=$(cut -d' ' -f1 /proc/uptime)"
journalctl -b -k -o short-monotonic --no-pager|awk '
 tolower($0)~/kgsl/ && tolower($0)~/ahb/{
  sub(/\].*kernel: /,"] ");print
 }'
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
