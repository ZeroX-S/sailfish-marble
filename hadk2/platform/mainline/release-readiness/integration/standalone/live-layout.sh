#!/bin/sh
# Read only system-owned mount and boot policy, no identities or files from home.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
echo "kernel=$(uname -r)"
for target in / /home;do
 echo "filesystem=$target|$(findmnt -rn -o SOURCE,FSTYPE,OPTIONS --mountpoint "$target")"
done
echo "system_target=$(systemctl get-default)"
for name in home.mount local-fs.target quotaon.service systemd-quotacheck.service oneshot-root.service sailfish-fpd.service marble-fp-hal.service;do
 printf 'unit=%s|' "$name"
 systemctl show "$name" -p LoadState -p ActiveState -p FragmentPath -p UnitFileState -p Result |tr '\n' '|'
 echo
done
if [ -r /etc/fstab ];then
 awk '$1 ~ /^\/dev\/(sailfish|mapper\/sailfish)/ && ($2=="/home" || $2=="/") {print "fstab=" $0}' /etc/fstab
fi
for p in /etc/fstab /etc/systemd/system/home.mount /etc/ssu/ssu.ini /etc/hw-release /usr/bin/timed /usr/sbin/mms-engine;do
 [ -e "$p" ] || continue
 stat -Lc 'system_file=%n|mode=%a|uid=%u|gid=%g' "$p"
done
grep -E '^(release|flavour|brand|domain|adaptation)=' /etc/ssu/ssu.ini
for k in model release domain flavour brand;do ssu "$k" 2>/dev/null|grep '^Device ' || :;done
for p in /var/lib/ofono /var/lib/nfcd /var/lib/sailfish-fpd /var/lib/marble-fingerprint/sailfish-fpd;do
 [ ! -d "$p" ] ||stat -Lc 'system_dir=%n|mode=%a|uid=%u|gid=%g' "$p"
done
if command -v getcap >/dev/null;then getcap /usr/bin/timed /usr/sbin/mms-engine;fi
echo "failed=$(systemctl --failed --no-legend|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
