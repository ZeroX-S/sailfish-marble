#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq ID=sailfishos /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
rpm -q glibc-common
rpm -q --filetriggers glibc-common
for tag in TRIGGERNAME TRANSFILETRIGGERNAME FILETRIGGERNAME;do
    entries=$(rpm -qa --qf "[%{=NAME}|%{$tag}\n]" 2>&1)
    if printf '%s\n' "$entries" |grep -E 'error:|incorrect format';then exit 15;fi
    echo "class=$tag"
    printf '%s\n' "$entries"|sort -u
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
