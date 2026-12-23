#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
systemctl --version|head -1
if command -v systemd-analyze;then
 systemd-analyze --help |grep -E 'condition|verify|root|generators|man=|offline' ||:
 rpm -qf /usr/bin/systemd-analyze
fi
for x in /etc/systemd/system/marble-ab-mark-successful.service /etc/systemd/system/graphical.target.wants/marble-ab-mark-successful.service;do
 stat -c '%n|%F|%u:%g:%a' "$x"
 [ ! -L "$x" ] ||readlink "$x"
done
for stem in /run/systemd/system /etc/systemd/system /usr/lib/systemd/system;do
 for f in "$stem"/marble-ab-mark-successful.service.d/*.conf "$stem"/marble-ab-.service.d/*.conf "$stem"/marble-.service.d/*.conf "$stem"/service.d/*.conf;do
  [ ! -e "$f" ] ||echo "dropin=$f"
 done
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
