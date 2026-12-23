#!/bin/sh
# Only static resolver roles, package, paths and process identity.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
rpm -qf /usr/lib/systemd/systemd-resolved /usr/bin/systemd-resolve /usr/lib64/libnss_resolve.so.2 ||:
systemctl show systemd-resolved.service -p MainPID -p NRestarts -p ActiveState -p User -p Group -p CapabilityBoundingSet -p FragmentPath -p DropInPaths
p=$(systemctl show systemd-resolved.service -p MainPID --value)
grep -E '^(Uid|Gid|CapEff|CapBnd):' "/proc/$p/status"
sha256sum "/proc/$p/exe"
for x in /lib/systemd/systemd-resolved /usr/lib/systemd/systemd-resolved /lib64/libnss_resolve.so.2 /usr/lib64/libnss_resolve.so.2 /etc/nsswitch.conf /usr/share/dbus-1/system.d/org.freedesktop.resolve1.conf;do
 if [ -r "$x" ];then sha256sum "$x";fi
done
grep '^hosts:' /etc/nsswitch.conf ||:
for x in /etc/systemd/resolved.conf /etc/systemd/resolved.conf.d/*;do
 [ ! -f "$x" ] ||grep -E '^(DNSStubListener=|LLMNR=|MulticastDNS=|DNSSEC=|DNSOverTLS=)' "$x"||:
done
ls -l /lib/systemd/systemd-resolved /usr/lib/systemd/systemd-resolved 2>/dev/null ||:
[ "$(cat /sys/class/net/wlan0/carrier)" = 1 ]
echo "loaded=$(wc -l </proc/modules)|end=$(cat /proc/sys/kernel/random/boot_id)"
