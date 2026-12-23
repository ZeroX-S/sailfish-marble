#!/bin/sh
# Compare only static adapter runtime assets. Never emit contents or user data.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
echo boot=$(cat /proc/sys/kernel/random/boot_id)
for p in $(rpm -qa --qf '%{NAME}\n'|grep '^adaptation-marble-'|sort -u);do
 rpm -V --noscripts "$p" 2>/dev/null |awk -v n="$p" '$NF!~/\/[.]_/ {print "delta|"n"|"$1"|"$NF}'
done
for d in /var/lib/marble-halium/wlan/assets/kernel /var/lib/marble-halium/hwc2/assets;do
 find "$d" -type f -name '*.ko' |sort|xargs -r sha256sum
done
grep -E '7[.]2[.]8|overlay|dummy' /usr/lib/modules-load.d/*marble* || :
echo end=$(cat /proc/sys/kernel/random/boot_id)
