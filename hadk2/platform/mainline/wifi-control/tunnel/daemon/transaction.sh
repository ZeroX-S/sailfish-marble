#!/bin/sh
# Only a new, unshared tmpfs RPM root. No service or boot changes.
set -eu
umask 077
case "$PWD" in /run/mbl-net.????????) ;;*)exit 31;;esac
[ "$1" = stack ] && [ "$2" = "$(readlink /proc/self/ns/net)" ]
[ "$(findmnt -nro FSTYPE --target .)" = tmpfs ]
[ "$(readlink /proc/1/ns/mnt)" != "$(readlink /proc/self/ns/mnt)" ]
base=3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e
pkg=adaptation-marble-connmand-trial
identity="$pkg-1.40+git44-1.aarch64|301f347649a61ce4ff9b6be4756943528f027593"
dir=/usr/libexec/marble-net-test
bb=/usr/libexec/marble-official/busybox
[ ! -e "$dir" ] && [ ! -L "$dir" ] ||exit 32
[ "$(pidof connmand)" = 5874 ] && [ ! -e /usr/lib64/connman/plugins ]
echo "6b4ebac0bf31704375c8b9096b35ed4400caed3ca0364c80e56bba83efcf07d9  manager.rpm"|sha256sum -c -
rpm -K --nosignature manager.rpm
qf='%{NEVRA}|%{SHA1HEADER}\n'
[ "$(rpm -qp --qf "$qf" manager.rpm)" = "$identity" ]
[ -z "$(rpm -qp --scripts manager.rpm)" ] && [ -z "$(rpm -qp --triggers manager.rpm)" ] && [ -z "$(rpm -qp --filetriggers manager.rpm)" ]
printf '%s\n' "$dir" "$dir/connmand" >wanted
rpm -qpl manager.rpm|sort|cmp - wanted
rpm -qa --qf "$qf" |sort >base
[ "$(wc -l <base)" = 800 ] && [ "$(sha256sum base|cut -c1-64)" = "$base" ]
mount --make-rprivate /
mkdir -m700 private-db
mount -t tmpfs -o mode=0700,size=144m,nosuid,nodev tmpfs private-db
r=$PWD/private-db/root
mkdir -p "$r/var/lib/rpm" "$r/etc"
printf 'root:x:0:0::/:/bin/sh\n' >"$r/etc/passwd"
printf 'root:x:0:\n' >"$r/etc/group"
rpmdb --exportdb >private-db/headers
rpmdb --root "$r" --dbpath /var/lib/rpm --importdb <private-db/headers
testdb(){
 [ "$r" = "$PWD/private-db/root" ] && [ "$(readlink -f "$r")" = "$r" ] &&
 [ "$(findmnt -nro FSTYPE --target "$r")" = tmpfs ] && [ ! -e "$r/proc" ] ||return 34
 "$bb" timeout -k 1 12 rpm --root "$r" --dbpath /var/lib/rpm "$@"
}
testdb -qa --qf "$qf" |sort |cmp - base
testdb -i --test --notriggers manager.rpm
testdb -i --notriggers manager.rpm
testdb -V --noscripts "$pkg"
testdb -qa --qf "$qf" |sort >installed
[ "$(wc -l <installed)" = 801 ];grep -Fxv "$identity" installed|cmp - base
echo "6aeec681c8fecbcf02084636263c47f0b2bd53dc1d97e8f6ccdf8aacdae805b9  $r$dir/connmand"|sha256sum -c -
[ "$(stat -c %u:%g:%a "$r$dir/connmand")" = 0:0:755 ]
echo "private_install=$identity|old=800|new=801|unrelated=800|root=tmpfs|hosts=0"
rc=0
"$bb" timeout -k 2 51 unshare --net --ipc --uts --mount --pid --fork --kill-child --propagation private /bin/sh isolate "$1" "$2" ||rc=$?
[ ! -d "$PWD/r/usr" ] && [ ! -e "$dir" ] && [ ! -L "$dir" ] ||exit 35
testdb -e --test --notriggers "$pkg"
testdb -e --notriggers "$pkg"
testdb -qa --qf "$qf"|sort|cmp - base
rpm -qa --qf "$qf"|sort|cmp - base
[ ! -e "$r$dir" ] && [ ! -L "$r$dir" ] && [ "$(pidof connmand)" = 5874 ]
echo "3af5783f66b7e734fa6d994ba6dc3de7d0d9a3228cb0ef673da2f7bc7f13146d  /proc/5874/exe"|sha256sum -c -
echo "rollback=800|sha=$base|files=absent|active_hosts_unchanged=1|test_status=$rc"
exit "$rc"
