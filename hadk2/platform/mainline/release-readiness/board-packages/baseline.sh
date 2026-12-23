#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
boot=$(cat /proc/sys/kernel/random/boot_id)
echo boot="$boot"
echo os=$(ssu re 2>/dev/null|tail -1) kernel=$(uname -r)
echo rpmdb=$(rpm --eval '%{_dbpath}')
command -v rpmdb || :
rpm --help|grep -E 'importdb|exportdb|notriggers|noscripts' || :
rpmdb --help 2>/dev/null|grep -E 'importdb|exportdb' || :
ls -1 /var/lib/rpm | head -20
du -sk /var/lib/rpm
echo rpm_count=$(rpm -qa|wc -l)
for i in droid-config-halium-marble adaptation-marble-halium-official-std adaptation-marble-native-aw88263s;do rpm -q --whatrequires "$i" |grep -v '^adaptation-marble-' || :;done
for f in /usr/share/marble-halium/android.conf /run/marble-hwc2-prepare/android.conf;do stat -c '%d:%i %n' "$f";done
findmnt -n -o TARGET,FSTYPE --target /usr/share/marble-halium/android.conf
cmp /usr/share/marble-halium/android.conf /run/marble-hwc2-prepare/android.conf
[ "$(stat -c '%d:%i' /usr/share/marble-halium/android.conf)" = "$(stat -c '%d:%i' /run/marble-hwc2-prepare/android.conf)" ]
stat -c '%a %U %G %n' /var/lib/ofono/provisioning
df -Pk / /run
echo memAvailable=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
echo end=$(cat /proc/sys/kernel/random/boot_id)
