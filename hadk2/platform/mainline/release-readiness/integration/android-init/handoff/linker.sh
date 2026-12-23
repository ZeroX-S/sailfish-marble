#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
g=$(lxc-info -pH -n android)
m=$(pidof hwservicemanager)
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$g|manager=$m"
for p in "$g" "$m";do
 r=/proc/$p/root
 echo "pid=$p|mnt=$(readlink "/proc/$p/ns/mnt")"
 ls -ld "$r/linkerconfig" "$r/linkerconfig/"* |head -13
 for f in "$r/linkerconfig/ld.config.txt" "$r/system/etc/ld.config.txt" "$r/vendor/etc/ld.config.txt" "$r/system/etc/ld.config.32.txt";do
  [ -f "$f" ] && sha256sum "$f" ||:
 done
 awk '$5 ~ /^\/linkerconfig/ {print $5, $6}' /proc/"$p"/mountinfo | head -6
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -pH -n android)"
