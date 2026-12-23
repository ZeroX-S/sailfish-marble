#!/bin/sh
# Never install a network extension into the running phone's root.
set -eu
umask 077
case "$PWD" in /run/mbl-net.????????) ;;*)exit 31;;esac
[ "$1" = stack ] && [ "$2" = "$(readlink /proc/self/ns/net)" ]
[ "$(findmnt -nro FSTYPE --target .)" = tmpfs ]
base=3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e
pkg=adaptation-marble-connman-vpn
name=$pkg-1.40+git44-1.aarch64
identity="$name|f7b069d3c3cba4696dd7c09dd4b18b849b89e2ab"
plugin=/usr/lib64/connman/plugins
conf=/etc/connman/main.conf.d/95-marble-vpn.conf
bb=/usr/libexec/marble-official/busybox
[ ! -e "$plugin" ] && [ ! -L "$plugin" ] && [ ! -e "$conf" ] && [ ! -L "$conf" ] ||exit 32
[ "$(rpm -q --qf '%{NEVRA}' adaptation-marble-halium-wlan-station)" = adaptation-marble-halium-wlan-station-0.1-56.1.aarch64 ]
echo '743c1bd23343af8089f47dfc6a704861339a938c5951d65eb58dc1cae9082b67  route.rpm' |sha256sum -c -
rpm -K --nosignature route.rpm
qf='%{NEVRA}|%{SHA1HEADER}\n'
[ "$(rpm -qp --qf "$qf" route.rpm)" = "$identity" ]
[ -z "$(rpm -qp --scripts route.rpm)" ] && [ -z "$(rpm -qp --triggers route.rpm)" ] && [ -z "$(rpm -qp --filetriggers route.rpm)" ]
printf '%s\n' "$conf" "$plugin" "$plugin/marble_vpn.so" >wanted
rpm -qpl route.rpm|sort|cmp - wanted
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
testdb -i --test --notriggers route.rpm
testdb -i --notriggers route.rpm
testdb -V --noscripts "$pkg"
testdb -qa --qf "$qf" |sort >installed
[ "$(wc -l <installed)" = 801 ];grep -Fxv "$identity" installed |cmp - base
echo "8fca32d49cb47fc558ab0681e671357360a98937c17391945540fa8ecab77671  $r$plugin/marble_vpn.so
5848c0e5157605d42ac4b60d9ab1f76511a46b9bbef188c65cb8c81bd3a19a59  $r$conf"|sha256sum -c -
[ "$(stat -c %u:%g:%a "$r$plugin/marble_vpn.so")" = 0:0:755 ] && [ "$(stat -c %u:%g:%a "$r$conf")" = 0:0:644 ]
echo "private_install=$identity|old=800|new=801|unrelated=800|root=tmpfs|hosts=0"
rc=0
"$bb" timeout -k 2 49 unshare --net --ipc --uts --mount --pid --fork --kill-child --propagation private /bin/sh isolate "$1" "$2" ||rc=$?
[ ! -d "$PWD/r/usr" ] && [ ! -e "$conf" ] && [ ! -e "$plugin" ] ||exit 35
testdb -e --test --notriggers "$pkg"
testdb -e --notriggers "$pkg"
testdb -qa --qf "$qf"|sort|cmp - base
rpm -qa --qf "$qf"|sort|cmp - base
[ ! -e "$r$plugin" ] && [ ! -L "$r$plugin" ] && [ ! -e "$r$conf" ] && [ ! -L "$r$conf" ]
echo "rollback=800|sha=$base|files=absent|active_hosts_unchanged=1|test_status=$rc"
exit "$rc"
