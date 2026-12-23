#!/bin/sh
# Restrict the output to system package checksums, statement counts, and
# the timing daemon's runtime capabilities. No keys, user files or clock writes.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
f=/etc/sailjail/permissions/Base.permission
sha256sum "$f"
echo "bytes=$(wc -c < "$f")"
echo "blank=$(grep -c '^[[:space:]]*$' "$f" || :)"
echo "cover=$(grep -Fxc 'env QT_QPA_GENERIC_PLUGINS=marblecoveralpha' "$f" || :)"
echo "marker=$(grep -Fxc '# adaptation-marble-halium-cover-alpha manages the following line' "$f" || :)"
echo "stripped=$(awk 'NF && $0!="# adaptation-marble-halium-cover-alpha manages the following line" && $0!="env QT_QPA_GENERIC_PLUGINS=marblecoveralpha"' "$f"|sha256sum|cut -c1-64)"
echo "effective=$(awk 'NF && $0 !~ /^[[:space:]]*#/ && $0!="env QT_QPA_GENERIC_PLUGINS=marblecoveralpha"' "$f"|sha256sum|cut -c1-64)"
for p in /usr/lib/systemd/user/timed.service /usr/lib/systemd/user/mms-engine.service;do sha256sum "$p";done
for n in timed mms-engine;do
 pid=$(pidof "$n" || :)
 case "$pid" in
  '')echo "absent=$n";continue;;
  *[!0-9]*)echo "multiple=$n";continue;;
 esac
 echo "process=$n|pid=$pid|exe=$(readlink /proc/"$pid"/exe)"
 awk '/^Cap(Eff|Prm|Amb):|^NoNewPrivs:|^Uid:/ {print $1 $2}' /proc/"$pid"/status
done
for p in /etc/systemd/user/timed.service.d/*.conf /usr/lib/systemd/user/timed.service.d/*.conf;do [ ! -f "$p" ] || sha256sum "$p";done
for p in /usr/lib/systemd/system/systemd-timedated.service /usr/lib/systemd/system/timed.service;do [ ! -f "$p" ] || sha256sum "$p";done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
[ "$boot" = "$(cat /proc/sys/kernel/random/boot_id)" ]
