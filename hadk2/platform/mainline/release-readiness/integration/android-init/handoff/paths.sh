#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
g=$(lxc-info -n android -pH)
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$g"
r=/proc/$g/root
ls -ld "$r"/apex/*vndk* "$r"/system/apex/*vndk* "$r"/vendor/lib64/libbase.so* 2>/dev/null||:
/usr/libexec/marble-official/busybox timeout -k 1 5 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
export PATH=/system/bin
getprop ro.vndk.version
ls -ld /apex/com.android.vndk* /apex/com.android.vndk*/lib64/libbase.so /system/lib64/vndk*/libbase.so /vendor/lib64/libbase.so* /vendor/lib64/vndk*/libbase.so /system_ext/*vndk* /system/lib64/libbase.so 2>/dev/null||:
awk '/^\[vendor\]/{found=1;next} found && /^\[/{exit} found && /search.paths|permitted.paths.*apex|libbase.so/ {print substr($0,1,181)}' /linkerconfig/ld.config.txt |head -29
echo "links"
for f in /apex/*;do [ ! -L "$f" ] ||echo "$f|$(readlink "$f")";done
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
