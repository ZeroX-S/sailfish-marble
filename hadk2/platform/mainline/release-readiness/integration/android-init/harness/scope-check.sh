#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
stat -f -c 'fs=%t|name=%T' /sys/fs/cgroup
findmnt -nro FSTYPE --target /sys/fs/cgroup
for f in /run/marble-unit-proof.*;do
 [ -d "$f" ] && [ ! -L "$f" ] ||continue
 echo "trace=$f|owner=$(stat -c '%u:%g:%a' "$f")|files=$(find "$f" -mindepth 1|wc -l)"
done
awk 'index($5,"/run/marble-unit-proof.")==1{n++}END{print "mounts="n+0}' /proc/self/mountinfo
unshare --help |grep -i cgroup
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
