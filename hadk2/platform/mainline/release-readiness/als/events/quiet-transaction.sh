#!/bin/sh
# This process is inside a separate mount namespace. The temporary mount
# disappears on exit. Never mount or format a block device.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
bb=/usr/libexec/marble-official/busybox
case "$1" in /run/marble-light-package.????????) ;; *) exit 78;;esac
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ] ||exit 79
mount --make-rprivate /
mount -t tmpfs -o mode=0700,size=832m,nodev,nosuid tmpfs "$1/ram"
export TMPDIR="$1/ram"
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 RPM_BUILD_NCPUS=1 ZSTD_NBTHREADS=1
grep -Eq '^Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo "limits=cpu0|nice=19|ram_mib=832|jobs=1"
cooldown(){
 sleep 1
 current=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)
 available=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
 echo "budget=$1|bat=$current|available_kib=$available|used_kib=$(df -Pk "$TMPDIR" |awk 'END{print $3}')"
 [ "$current" -lt 355 ] && [ "$available" -gt 5000000 ] ||exit 80
}
cooldown entry
