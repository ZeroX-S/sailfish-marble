#!/bin/sh
# Read-only. Only packaged supervisor scripts and their own metadata.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
bb=/usr/libexec/marble-official/busybox
for n in marble-halium-modem marble-halium-vibrator marble-halium-camera marble-halium-wlan-station marble-fp-hal marble-official-gnss marble-official-ims marble-ims-ipv6-policy;do
 echo "unit=$n"
 systemctl show "$n" -p MainPID -p NRestarts -p ActiveState -p TasksCurrent -p KillMode -p TimeoutStopUSec -p DropInPaths -p Restart -p FailureAction -p SendSIGKILL -p NotifyAccess|tr '\n' '|';echo
 u=/etc/systemd/system/$n.service
 [ ! -f "$u" ] ||grep -E '^(Type|Requires|ExecStart|ExecStopPost|RuntimeDirectory|EnvironmentFile|BindsTo)=' "$u"|head -10
 p=$(systemctl show "$n" -p MainPID --value)
 echo "cwd=$(readlink "/proc/$p/cwd")|children=$(wc -w <"/proc/$p/task/$p/children")"
done
for s in /usr/libexec/marble-official/ims/start-official-ims.sh /usr/libexec/marble-official/gnss/start-gnss.sh /usr/libexec/marble-official/marble-halium-modem/modem-start /usr/libexec/marble-halium-modem/modem-radio.sh /usr/libexec/marble-halium-modem/modem-storage.sh /run/marble-halium-camera/phone-android-camera3.sh /run/marble-halium-vibrator/phone-vibrator-probe.sh;do
 [ -f "$s" ] ||continue
 sha256sum "$s"
 grep -nE '^(while | +while |.*systemctl is-active |.*kill -0 |.*[a-z0-9_]+_unit=|.*sleep (1|2)$)' "$s" |tail -14|cut -c1-154
done
echo "shell=$(readlink -f /bin/sh)|lib=$($bb timeout -k 1 4 systemctl --version|head -1)"
ls -d /run/marble-halium-modem/*/netmgr/socket/netmgr_connect_socket /run/marble-halium-modem/*/*/netmgr/socket/netmgr_connect_socket 2>/dev/null|wc -l
for u in /sys/fs/cgroup/system.slice/marble-*.service;do
 n=${u##*/}
 case "$n" in marble-qcril-*|marble-netmgr-*|marble-*-tftp-*|marble-netd-*|marble-camera-*|marble-vibrator-*) printf "peer=%s|main=%s|running=%s\n" "${n%-*}" "$(systemctl show "$n" -p MainPID --value)" "$(systemctl show "$n" -p ActiveState --value)";;esac
done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
