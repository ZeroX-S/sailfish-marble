#!/bin/sh
set -eu
umask 077
[ "$$" = 1 ]
case "$PWD" in /run/mbl-hold.????????) ;;*) exit 15;;esac
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
mount --make-rprivate /
r=$PWD/view
mount -t tmpfs -o size=12m,nodev,nosuid,mode=0700 tmpfs "$r"
for part in bin sbin lib lib64 usr/bin usr/sbin usr/lib64;do
    mkdir -p "$r/$part"
    mount --bind "/$part" "$r/$part"
    mount -o remount,bind,ro,nodev,nosuid "$r/$part"
done
mkdir -p "$r"/proc "$r"/dev "$r"/sys "$r"/etc "$r"/trial "$r"/usr/lib/systemd
lib=/usr/lib/systemd/libsystemd-shared-238.so
echo "deaf8edff81c6476f82c3b58fc477a1c46a6bf8409a805436d39f3effaee3a5b  $lib"|sha256sum -c -
cp "$lib" "$r$lib"
cp condition test.sh protect.sh old.service new.service original.conf "$r/trial/"
chmod 755 "$r/trial/condition"
echo 'limits=cpu0|nice=19|ram_mib=12|network=lo'
env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C chroot "$r" /usr/sbin/capsh --drop=all --no-new-privs --shell=/bin/sh -- /trial/test.sh
