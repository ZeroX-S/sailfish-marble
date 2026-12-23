#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for unit in mce sensorfwd;do
  systemctl show "$unit" -p MainPID -p ActiveState -p NRestarts -p ExecStart -p DropInPaths -p BindReadOnlyPaths -p FragmentPath -p NeedDaemonReload
  systemctl cat "$unit" 2>/dev/null |grep -E '^(ExecStart|BindReadOnlyPaths|# /|Type=|RootDirectory|NoNewPrivileges|PrivateMounts|Restart=)' ||:
done
for f in /usr/libexec/marble-official/mce/mce /usr/sbin/mce /etc/systemd/system/mce.service.d/99-marble-dt2w-scale.conf /usr/lib64/mce/modules/filter-brightness-als.so /etc/mce/10mce.ini /etc/mce/20als-defaults.ini /etc/mce/92-marble-dt2w-scale.ini /etc/mce/93-marble-memory.ini;do
 [ -f "$f" ] && sha256sum "$f" || :
done
for f in /usr/lib64/marble-als/mce /usr/lib/systemd/system/mce.service.d/99-marble-light.conf;do [ ! -e "$f" ] && [ ! -L "$f" ] ||exit 33;done
pid=$(pidof mce)
awk '$6~/\/mce\/modules\/.*[.]so/ && $2~/x/{print "loaded=" $6}' "/proc/$pid/maps"|sort -u
rpm -q mce adaptation-marble-halium-official-std adaptation-marble-mce-memory adaptation-marble-sensorfw-als adaptation-marble-halium-sensors
rpm -V --noscripts adaptation-marble-mce-memory adaptation-marble-sensorfw-als
echo "bl_power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|t=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
