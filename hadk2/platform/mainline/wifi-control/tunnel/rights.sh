#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
rpm -V --noscripts connman-configs-sailfish connman connman-plugin-vpn-wireguard
for f in /etc/connman/vpn-dbus-access.conf /etc/connman/connman-vpn.conf /usr/share/dbus-1/system.d/connman-vpn-dbus.conf;do
 sha256sum "$f"
 grep -vE '^(#|;|$|[[:space:]]*#)' "$f" |head -54
done
for f in /etc/connman/connman-vpn.conf.d/*.conf /etc/connman/main.conf.d/*.conf;do
 [ -f "$f" ] ||continue
 rpm -qf --qf 'upstream=%{NEVRA}\n' "$f" ||continue
 echo "file=${f##*/}"
 grep -E '^(StorageRoot|StorageRootPermissions|FileSystemIdentity|UserStorage|PersistentStorage|AlwaysConnectTechnologies|DisablePlugins|DefaultAutoConnectTechnologies|Enable.*User|Enable.*Agent) *=' "$f"||:
done
getent group |awk -F: '$1 ~ /^(inet|vpn|privileged|net_admin|system|users|netdev|network|radio|messagebus|sailfish-system|connman)$/ {print "group="$1":"$3}'
getent passwd |awk -F: '$1 ~ /^(messagebus|defaultuser|system|connman|nobody)$/ {print "id="$1":"$3":"$4}'
echo "arch=$(uname -m)|root=$(findmnt -nro FSTYPE --target /)|uid=$(id -u defaultuser)"
echo "loaded=$(wc -l </proc/modules)|end=$(cat /proc/sys/kernel/random/boot_id)"
