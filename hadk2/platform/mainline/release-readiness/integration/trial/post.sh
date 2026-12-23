#!/bin/sh
set -eu
for p in /run/mbl-pair9.* /run/marble-trial /marble-trial9 /usr/share/marble-init-policy /run/marble-halium/hardware-policy;do
 [ ! -e "$p" ] && [ ! -L "$p" ] ||exit 12
done
if grep -E '/(mbl-pair9[.]|marble-trial)' /proc/self/mountinfo;then exit 13;fi
echo 'temporary=absent|mounts=absent|trial_root=absent|production_policy=absent'
rpm -V --noscripts adaptation-marble-dsme-temperature
echo "observed_os_packages=$(/usr/libexec/marble-official/busybox timeout -k 2 14 taskset -c 0 nice -n 19 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' |sort|sha256sum|cut -d' ' -f1)"
echo "boot_end=$(cat /proc/sys/kernel/random/boot_id)"
