#!/bin/sh
# Sourced from lab.sh under the private mount PID and network namespaces.
# The RPM database and payload live in a second tmpfs, never under the
# read-only usr of the editor. The real keyboard owns a file trigger.
set -eu
[ "$$" = 1 ] && [ "$(readlink /proc/self/ns/mnt)" != "$1" ] ||exit 51
[ "$r" = "$PWD/root" ] && [ "$(findmnt -nr -o FSTYPE --mountpoint "$r")" = tmpfs ] ||exit 52
pkg=adaptation-marble-pinyin-compat
qf='%{NEVRA}|%{SHA1HEADER}\n'
rpm -K --nosignature old.rpm new.rpm
sha256sum -c - <<'PINS'
35f0bd9469fad03eb04a0764960bf19bf6f0e4f9b0b7a7a58f985cfcc49b36b1  old.rpm
d42a6eca74fd764db61e333f29b5f832807b2509f7bec2be1558af3e6f362b52  new.rpm
PINS
[ "$(rpm -qp --qf "$qf" new.rpm)" = "$pkg-0.1-4.noarch|270538c6bc40c1dfad3c8c685ef7203668929048" ]
[ "$(rpm -qp --qf "$qf" old.rpm)" = "$(rpm -q --qf "$qf" "$pkg")" ]
for kind in scripts triggers filetriggers; do
 [ -z "$(rpm -qp --"$kind" new.rpm)" ] && [ -z "$(rpm -qp --"$kind" old.rpm)" ] ||exit 53
done
rpm -q --filetriggers jolla-keyboard |grep -Fq 'try-restart maliit-server.service'
rpm -qpR old.rpm |grep -v '^rpmlib(' |sort >old.requires
rpm -qpR new.rpm |grep -v '^rpmlib(' |sort |cmp - old.requires
[ "$(wc -l <old.requires)" = 4 ]
echo 'dependencies=4|unchanged=1|stock_trigger=detected|suppressed=1'
t=$PWD/rpm-tmpfs
mkdir "$t"
mount -t tmpfs -o mode=0755,size=148m,nosuid,nodev,noexec tmpfs "$t"
[ "$(findmnt -nr -o FSTYPE --mountpoint "$t")" = tmpfs ]
tree=$t/tree
mkdir -p "$tree/var/lib/rpm" "$tree/etc"
printf 'root:x:0:0::/root:/bin/false\n' >"$tree/etc/passwd"
printf 'root:x:0:\n' >"$tree/etc/group"
db(){
 [ "$tree" = "$PWD/rpm-tmpfs/tree" ] && [ "$(readlink -f "$tree")" = "$tree" ] && [ ! -e "$tree/proc" ] && [ ! -e "$tree/bin/sh" ] ||return 54
 /usr/libexec/marble-official/busybox timeout -k 1 12 rpm --root "$tree" --dbpath /var/lib/rpm "$@"
}
rpmdb --exportdb >"$t/headers"
rpmdb --root "$tree" --dbpath /var/lib/rpm --importdb <"$t/headers"
db -qa --qf "$qf"|sort >"$t/before"
[ "$(wc -l <"$t/before")" = 800 ] && [ "$(sha256sum "$t/before"|cut -c1-64)" = 3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e ] ||exit 55
old="$PWD/old.rpm"
new="$PWD/new.rpm"
# Materialize only the five old files from the verified release 2 payload.
db -U --replacepkgs --noscripts --notriggers "$old"
db -V --noscripts "$pkg"
db -qa --qf "$qf" |sort |cmp - "$t/before"
view(){
 case "$1" in
  before|restored) rel=2;count=5;;
  upgrade) rel=4;count=13;;
  *) return 56;;
 esac
 [ "$(db -q "$pkg")" = "$pkg-0.1-$rel.noarch" ]
 [ "$(db -ql "$pkg"|wc -l)" = "$count" ]
 [ "$(readlink "$tree$base/handlers/Xt9CpInputHandler.qml")" = MarblePinyinInputHandler.qml ]
 [ "$(readlink "$tree$base/layouts/marble_zh_cn_pinyin.qml")" = zh_cn_pinyin.qml ]
 cmp "$tree$base/layouts/marble_zh_cn_pinyin.conf" "$base/layouts/marble_zh_cn_pinyin.conf"
 cmp "$tree$base/handlers/MarblePinyinPredictor.qml" "$base/handlers/MarblePinyinPredictor.qml"
 if [ "$rel" = 2 ];then
  cmp "$tree$base/handlers/MarblePinyinInputHandler.qml" "$base/handlers/MarblePinyinInputHandler.qml"
  [ ! -e "$tree$base/handlers/MarbleStrokeData.js" ] && [ ! -e "$tree$base/handlers/MarbleStroke.js" ] && [ ! -e "$tree/usr/share/licenses/$pkg" ] ||exit 57
 fi
 echo "private=$1|nevra=$(db -q "$pkg")|entries=$count|headers=$(db -qa|wc -l)"
 mount --bind "$tree$base/handlers" "$share/handlers"
 mount -o remount,bind,ro,nodev,nosuid,noexec "$share/handlers"
 mount -t overlay -o "ro,nosuid,nodev,lowerdir=$tree$base/layouts:$base/layouts" overlay "$share/layouts"
 run_editor "$1"
 umount "$share/layouts"
 umount "$share/handlers"
}
view before
db -U --test --noscripts --notriggers "$new"
db -U --noscripts --notriggers "$new"
db -V --noscripts "$pkg"
db -qa --qf "$qf"|sort >"$t/after"
[ "$(wc -l <"$t/after")" = 800 ]
grep -v "^$pkg-" "$t/before" >"$t/others"
grep -v "^$pkg-" "$t/after" |cmp - "$t/others"
view upgrade
db -U --test --oldpackage --noscripts --notriggers "$old"
db -U --oldpackage --noscripts --notriggers "$old"
db -V --noscripts "$pkg"
db -qa --qf "$qf"|sort |cmp - "$t/before"
view restored
echo 'transaction=restored|headers=800|other_headers=799|files=5|scripts=0|live_install=0'
