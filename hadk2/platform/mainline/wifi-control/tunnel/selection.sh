#!/bin/sh
# Read only the packaged service script and non-profile plugin selection.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
[ "$(pidof connmand):$(pidof connman-vpnd):$(pidof systemd-resolved)" = 5874:5878:311 ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
sha256sum /usr/sbin/connmand /proc/5874/exe
for d in /usr/lib64/connman /usr/lib64/connman/plugins /usr/lib64/connman/plugins-vpn /etc/connman/main.conf.d;do
 if [ -d "$d" ];then echo "dir=$d|state=$(stat -c %u:%g:%a "$d")|owner=$(rpm -qf "$d" ||:)";else echo "absent=$d";fi
done
for n in /etc/connman/main.conf /etc/connman/main.conf.d/*.conf;do
 [ -f "$n" ] && rpm -qf "$n" >/dev/null ||continue
 sha256sum "$n"
 grep -Ei '^(DisablePlugins|plugin|noplugin|Ipv4StatusUrl|EnableOnlineCheck|NetworkInterfaceBlacklist|StorageRoot)=' "$n"|cut -c1-166 ||:
done
systemctl show connman -p DropInPaths -p ActiveState -p MainPID -p NRestarts -p NeedDaemonReload
for n in /etc/systemd/system/connman.service.d/*.conf /usr/lib/systemd/system/connman.service.d/*.conf;do
 [ -f "$n" ] ||continue
 sha256sum "$n"
 grep -Ei '^(Bind(ReadOnly)?Paths|ExecStart)=' "$n"|cut -c1-179||:
done
rpm -q --qf 'pkg=%{NEVRA}|%{SHA1HEADER}\n' connman connman-configs-sailfish connman-plugin-vpn-wireguard adaptation-marble-halium-wlan-station ||:
echo "loaded=$(wc -l </proc/modules)|end=$(cat /proc/sys/kernel/random/boot_id)"
