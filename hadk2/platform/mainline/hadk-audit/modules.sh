#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$(uname -r)" = 7.2.8 ]
cd /lib/modules/7.2.8
find . -type f -name '*.ko' -exec sha256sum '{}' + |sort -k2
echo =owners
rpm -qa --qf '[%{FILENAMES}\n]' |grep -E '^/lib/modules/7\.2\.8/.+\.ko$' |sort |while read -r f;do echo "$f $(rpm -qf "$f")";done
echo =active
while read -r mod size count deps status addr rest;do
 p=/sys/module/$mod/notes/.note.gnu.build-id
 if [ -r "$p" ];then id=$(od -An -tx1 -v "$p"|tr -d ' \n');else id=unavailable;fi
 printf 'loaded|%s|%s|%s\n' "$mod" "$status" "$id"
done </proc/modules
echo =other
find /usr/share/marble-* /usr/libexec/marble-* /var/lib/marble-halium/hwc2/assets /run/marble-hwc2-prepare /run/marble-halium-camera -name '*.ko' -type f -exec sha256sum '{}' + |sort -k2
echo end_boot=$(cat /proc/sys/kernel/random/boot_id)
