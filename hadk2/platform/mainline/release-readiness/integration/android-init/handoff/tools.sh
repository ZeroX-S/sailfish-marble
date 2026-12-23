#!/bin/sh
set -eu
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
command -v socat ||:
command -v nc ||:
command -v perl ||:
/usr/libexec/marble-official/busybox --list | grep -E 'socat|logger|nc$|netcat|syslogd|udpsvd'
g=$(lxc-info -n android -pH)
ls -l /proc/"$g"/root/system/bin/nc /proc/"$g"/root/system/bin/socat 2>/dev/null || :
for f in /proc/"$g"/root/vendor/etc/*health* /proc/"$g"/root/system/bin/hidl*;do [ ! -f "$f" ] || echo "observed=$f";done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
