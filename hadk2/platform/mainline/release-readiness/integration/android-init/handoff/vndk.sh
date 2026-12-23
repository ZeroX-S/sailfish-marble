#!/bin/sh
set -eu
p=$(lxc-info -n android -pH)
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$p"
mount --help 2>&1 | grep -e canonicalize -e '--bind' ||:
ls -l /bin/mount
for dir in /apex/com.android.vndk.v32 /apex/com.android.vndk.current /linkerconfig;do
 for base in /proc/"$p"/root /run/marble-halium/root;do
  f="$base$dir"
  [ ! -e "$f" ] || stat -Lc '%n|dev=%d|inode=%i' "$f"
  case "$dir" in /apex/*) [ ! -r "$f/lib64/libbase.so" ] ||sha256sum "$f/lib64/libbase.so";;esac
 done
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
