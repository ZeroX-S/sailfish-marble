#!/bin/sh
set -eu
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for p in jolla-settings-system-brightness jolla-settings-system;do
 rpm -V --noscripts "$p" |head -4
 rpm -ql "$p" |grep -Ei 'light|display|brightness' |head -30|while read -r f;do
 case "$f" in *.qml|*.json|*.desktop)
 echo "file=$f"
 grep -Ein 'sensor|automatic|adjust|adaptive|brightness|als_' "$f" |cut -c1-146|head -22;;esac
 done
done
cat /usr/share/csd/settings.d/92-marble-verified-hw-settings.ini
