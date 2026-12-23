#!/bin/sh
# Check the installed init branch and every active bind from the host.
# Do not start a client inside Android or read any personal data.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
p=$(lxc-info -n android -pH)
echo "boot=$boot|init=$p|kernel=$(uname -r)"
pkg=adaptation-marble-init-policy
rpm -V --noscripts "$pkg"
rpm -q --qf 'rpm=%{NEVRA}|%{SHA1HEADER}\n' "$pkg"
qf='%{NEVRA}|%{SHA1HEADER}\n'
echo "headers=$(rpm -qa|wc -l)|names=$(rpm -qa --qf '%{NAME}\n'|sort -u|wc -l)|digest=$(rpm -qa --qf "$qf"|sort|sha256sum|cut -c1-64)"
echo "prior=$(rpm -qa --qf "$qf"|grep -v '^adaptation-marble-init-policy-'|sort|sha256sum|cut -c1-64)"
echo "identity=$(rpm -q adaptation-marble-native-aw88263s)|keyboard=$(rpm -q adaptation-marble-pinyin-compat)"
data=/usr/share/marble-init-policy
cmd=/usr/libexec/marble-policy-launch
base=/run/marble-halium
live=$base/hardware-policy
(cd "$cmd"; sha256sum -c launcher.sha256;sha256sum select.sh launcher.sha256)
(cd "$data"; sha256sum -c SHA256SUMS >/dev/null;sha256sum SHA256SUMS)
(cd /; sha256sum -c "$data/board.sha256" >/dev/null)
(cd "$base/root"; sha256sum -c "$data/host.sha256" >/dev/null)
(cd "$live"; sha256sum -c "$data/candidate.sha256" >/dev/null)
sha256sum "$base/android.conf" "$live/android.conf" "$live/health-capacity.so"
echo "inputs=$(wc -l < "$data/host.sha256")|outputs=$(wc -l < "$data/candidate.sha256")"
echo "policy_log_begin"
journalctl -b -u droid-hal-init.service --no-pager -o cat |grep -E '^(policy_published=|marble_policy=|marble_halium_lxc=|policy_error=|stage_refused=)' ||:
echo "policy_log_end"
health=vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so
count=0
# Compare host-device and inode for every actual read-only file.
while read -r key eq from dst kind attrs rest;do
 case "$from" in "$live"/*) ;;*)continue;;esac
 [ "$key:$eq:$kind:$rest" = 'lxc.mount.entry:=:none:0 0' ] ||exit 25
 case "$dst" in *..*|/*)exit 26;;"$health") [ "$attrs" = bind,ro,nosuid,nodev ] && [ "$from" = "$live/health-capacity.so" ] ||exit 27;;
 system/bin/on-post-data.sh|system/etc/init/*.rc|vendor/etc/init/*.rc)
  [ "$attrs" = bind,ro ] && [ "$from" = "$live/$dst" ] ||exit 28;;
 *)exit 29;;esac
 [ "$(stat -Lc %d:%i "$from")" = "$(stat -Lc %d:%i "/proc/$p/root/$dst")" ]
 awk -v target="/$dst" '$5==target && $6~/(^|,)ro(,|$)/ && $4~/hardware-policy\//{n++}END{exit n!=1}' "/proc/$p/mountinfo" ||exit 30
 count=$((count+1))
done < "$live/android.conf"
echo "binds=$count|unique=$(awk '$4~/hardware-policy\//&&$6~/(^|,)ro(,|$)/ {seen[$5]=1}END{print length(seen)}' "/proc/$p/mountinfo")"
[ "$count" = 42 ]
[ "$(readlink "/proc/$p/root/dev/marble-health-qcom-battmgr-capacity")" = /sys/class/power_supply/qcom-battmgr-bat/capacity ]
[ "$(cat "/proc/$p/root/sys/class/power_supply/qcom-battmgr-bat/capacity")" = "$(cat /sys/class/power_supply/qcom-battmgr-bat/capacity)" ]
echo "capacity_native_and_android=$(cat /sys/class/power_supply/qcom-battmgr-bat/capacity)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)|pid=$(lxc-info -n android -pH)|wifi=$(cat /sys/class/net/wlan0/carrier)|failed=$(systemctl --failed --no-legend|wc -l)"
