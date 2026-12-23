#!/bin/sh
# A tmpfs root containing only the original distribution tools and a private bus.
set -eu
umask 022
case "$PWD" in /run/mbl-net.????????) ;;*)exit 31;;esac
mount --make-rprivate /
[ "$(readlink /proc/self/ns/net)" != "$2" ] && [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
r=$PWD/r
mkdir "$r";mount -t tmpfs -o mode=0755,size=32m,nodev,nosuid tmpfs "$r"
for n in /bin /sbin /lib /lib64 /usr /etc/connman /etc/dbus-1 /etc/systemd /run/systemd/resolve /dev /run/dbus /var/lib/connman-vpn /var/lib/connman /home/.system/var/lib/connman-vpn /home/.system/var/lib/connman /home/defaultuser /proc /sys /tmp;do mkdir -p "$r$n";done
for f in bin sbin lib lib64 usr;do
 mount --bind "/$f" "$r/$f"
 mount -o remount,bind,ro,nosuid,nodev "$r/$f"
done
for f in /dev/random /dev/urandom /dev/null /dev/zero;do touch "$r$f";mount --bind "$f" "$r$f";done
mount -t proc -o ro,nosuid,noexec,nodev proc "$r/proc"
mount -t sysfs -o ro,nosuid,noexec,nodev sysfs "$r/sys"
[ "$(ls "$r/sys/class/net")" = lo ]
cp /etc/connman/vpn-dbus-access.conf /etc/connman/connman-vpn.conf /etc/connman/main.conf "$r/etc/connman/"
cp /etc/sailfish-release "$r/etc"
printf 'root:x:0:0::/:/bin/sh\nmessagebus:x:82:82::/tmp:/bin/false\nnobody:x:65534:65534::/tmp:/bin/false\ndefaultuser:x:100000:100000::/home/defaultuser:/bin/false\n' >"$r/etc/passwd"
printf 'root:x:0:\nmessagebus:x:82:\nnobody:x:65534:\nprivileged:x:995:\ndefaultuser:x:100000:\n' >"$r/etc/group"
printf 'passwd: files\ngroup: files\nhosts: files dns\n' >"$r/etc/nsswitch.conf"
echo '127.0.0.1 localhost' >"$r/etc/hosts"
ln -s /run/systemd/resolve/stub-resolv.conf "$r/etc/resolv.conf"
echo 'systemd-resolve:x:998:996::/run/systemd/resolve:/bin/false' >>"$r/etc/passwd"
echo 'systemd-resolve:x:996:' >>"$r/etc/group"
chown 998:996 "$r/run/systemd/resolve"
printf '[Resolve]\nLLMNR=no\nMulticastDNS=no\nFallbackDNS=\nDNSStubListener=yes\n' > "$r/etc/systemd/resolved.conf"
chmod 644 "$r/etc/systemd/resolved.conf"

echo '4a226e7c5a7e4d10bc62431d15e88326' >"$r/etc/machine-id"
ln -s /run "$r/var/run";chmod 1777 "$r/tmp";chown 100000:100000 "$r/home/defaultuser"
cp job "$r/run/"
for f in *.inc;do [ ! -f "$f" ]||cp "$f" "$r/run/";done
install -m 755 client "$r/run/wg"
exec env -i HOME=/tmp PATH=/run:/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C chroot "$r" /bin/sh /run/job "$1"
