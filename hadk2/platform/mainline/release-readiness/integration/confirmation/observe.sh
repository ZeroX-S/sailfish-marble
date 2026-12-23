#!/bin/sh
# Existing service state, unit-file hashes and its own prior message only.
# Do not call the A/B tool or perform any block-device access.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
case "$(uname -r)" in 7.2.8) ;; *)exit 1;;esac
id=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$id|lxc=$(lxc-info -n android -pH)|uptime=$(cut -d' ' -f1 /proc/uptime)"
unit=marble-ab-mark-successful.service
sha256sum "/etc/systemd/system/$unit" /usr/libexec/marble-official/ab/marble-ab-mark-successful
rpm -qf "/etc/systemd/system/$unit" /usr/libexec/marble-official/ab/marble-ab-mark-successful
for name in graphical.target marble-halium-hwc2-session.service droid-hal-init.service "$unit" start-user-session.service display.service;do
 raw=$("$bb" timeout -k 1 3 systemctl show "$name" -p ActiveEnterTimestampMonotonic -p ExecMainStartTimestampMonotonic -p ExecMainExitTimestampMonotonic -p ActiveState -p SubState -p Result -p NRestarts -p ExecMainStatus -p MainPID)
 echo "unit=$name|$(echo "$raw"|tr '\n' '|')"
done
"$bb" timeout -k 1 3 systemctl show "$unit" -p FragmentPath -p DropInPaths -p UnitFileState -p ConditionResult -p After -p Requisite -p NeedDaemonReload -p TimeoutStartUSec
"$bb" timeout -k 1 6 taskset -c 0 nice -n 19 journalctl --no-pager -b -u "$unit" -n 20 -o short-monotonic |awk '
 /^\[[ ]*[0-9]+[.][0-9]+\]/ && /marble_ab=/{split($0,a,"]");sub(/^\[[ ]*/,"",a[1]); sub(/^.*marble_ab=/,"");if($0~/^[0-9a-z_=|-]+$/)print "entry="a[1]"|marble_ab="$0}'
echo "clicks=$(getconf CLK_TCK)"
for name in lipstick pulseaudio;do
 p=$(pidof "$name")
 echo "process=$name|pid=$p|start=$(awk '{print $22}' "/proc/$p/stat")"
done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temperature=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
