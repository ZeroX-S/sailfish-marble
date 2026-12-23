#!/bin/sh
# Retrieve counters and metadata only, after a separately authorized boot.
# Do not run the collector here: a late launch is not early-boot evidence.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b|kernel=$(uname -r)|os=5.3.0.26"
dir=/run/marble-early-log
unit=marble-early-log.service
base=/run/systemd/system
[ -d "$dir" ] || { echo 'early_window=absent';exit 0; }
[ ! -L "$dir" ] && [ "$(stat -c %u:%g:%a "$dir")" = 0:0:700 ]
[ "$(findmnt -nro FSTYPE --target "$dir")" = tmpfs ]
[ "$(readlink "$base/sysinit.target.wants/$unit")" = "../$unit" ]
for f in "$dir/reader" "$base/$unit";do
 [ -f "$f" ] && [ ! -L "$f" ] && [ "$(stat -c %u:%g:%h "$f")" = 0:0:1 ]
 sha256sum "$f"
done
[ "$(systemctl show "$unit" -p FragmentPath --value)" = "$base/$unit" ]
[ -z "$(systemctl show "$unit" -p DropInPaths --value)" ]
[ "$(systemctl show "$unit" -p NRestarts --value)" = 0 ]
[ "$(systemctl show "$unit" -p Result --value)" = success ]
[ "$(systemctl show "$unit" -p ExecMainStatus --value)" = 0 ]
echo "service=successful|start=$(systemctl show "$unit" -p ExecMainStartTimestampMonotonic --value)|stop=$(systemctl show "$unit" -p ExecMainExitTimestampMonotonic --value)"
for name in begin switch follow;do
 f=$dir/$name
 [ -f "$f" ] && [ ! -L "$f" ] && [ "$(stat -c %u:%g:%h:%a "$f")" = 0:0:1:600 ]
 [ "$(wc -c < "$f")" -le 768 ] && [ "$(wc -l < "$f")" = 1 ]
 grep -E "^schema=marble-kmsg-1[|]boot=${b}[|]phase=${name}([|][a-z_]+=[0-9]+)+$" "$f"
done
set -- /var/lib/marble-boot-history/????????-"$b".state
[ "$#" = 1 ] && [ ! -L "$1" ] && [ -f "$1" ] && [ "$(stat -c %u:%g:%a "$1")" = 0:0:600 ]
grep -Fxq "boot_id=$b" "$1"
grep -Fxq report=valid "$1"
grep -Fxq status=handoff-complete "$1"
grep -E '^(started_ms|finished_ms|visible_samples|lit_samples)=[0-9]+$' "$1"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
