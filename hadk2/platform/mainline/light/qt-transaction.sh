#!/bin/sh
# Private RPM installation with all upstream preinstall checks enabled.
# No host mount survives this namespace. No bus, /sys or user home inside.
set -eu
[ "$$" = 1 ]
case "$PWD" in /run/marble-als-session.????????) ;;*)exit 26;;esac
mount --make-rprivate /
t=$PWD/isolated
mkdir "$t"
mount -t tmpfs -o mode=0700,size=256m,nodev,nosuid tmpfs "$t"
r=$t/root
mkdir -p "$r"/bin "$r"/usr/bin "$r"/lib "$r"/lib64 "$r"/usr/lib64 "$r"/dev "$r"/etc "$r"/var/lib/rpm "$r"/tmp "$t"/upper "$t"/work
for n in bin lib lib64 usr/bin;do
 mount --bind "/$n" "$r/$n"
 mount -o remount,bind,ro,nosuid,nodev "$r/$n"
done
mount -t overlay -o "lowerdir=/usr/lib64,upperdir=$t/upper,workdir=$t/work,nodev,nosuid" overlay "$r/usr/lib64"
for n in null zero random urandom;do touch "$r/dev/$n";mount --bind "/dev/$n" "$r/dev/$n";done
printf 'root:x:0:0::/:/bin/sh\n' >"$r/etc/passwd"
printf 'root:x:0:\n' >"$r/etc/group"
[ ! -e "$r/run" ] && [ ! -e "$r/sys" ] && [ ! -e "$r/home" ] ||exit 11
for f in /usr/libexec/marble-official/mce/mce /etc/systemd/system/mce.service.d/99-marble-dt2w-scale.conf /usr/lib/systemd/system/mce.service /etc/mce/92-marble-dt2w-scale.ini;do
 mkdir -p "$r${f%/*}"
 cp -p "$f" "$r$f"
done
db(){
 [ "$r" = "$PWD/isolated/root" ] && [ "$(findmnt -nro FSTYPE --target "$r")" = tmpfs ] ||exit 14
 /usr/libexec/marble-official/busybox timeout -k 2 18 rpm --root "$r" --dbpath /var/lib/rpm "$@"
}
qf='%{NEVRA}|%{SHA1HEADER}\n'
names='qt5-qtsensors-plugin-sensorfw adaptation-marble-sensorfw-als adaptation-marble-sensor-inventory'
plugin=/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so
rpm -qa --qf "$qf"|sort >"$t/live"
echo "45baf6ed569125dd238d64801dd1c88a5170a532ee7ef79ad513793519cb63f1  $t/live"|sha256sum -c -
rpm -V --noscripts $names
rpm -q --qf "$qf" $names|sort >"$t/expected"
rpm -qp --qf "$qf" old/*.rpm |sort|cmp - "$t/expected"
for dir in old new;do
 rpm -qp --qf '[%{FILENAMES}|%{FILEMODES:octal}|%{FILELINKTOS}\n]' "$dir"/*.rpm|sort > "$t/$dir.paths"
 rpm -qp --qf '[%{FILENAMES}|%{FILEDIGESTS}\n]' "$dir"/*.rpm|sort |grep -Fv "$plugin|" > "$t/$dir.data"
 rpm -qp --qf "$qf" "$dir"/*.rpm|sort
 rpm -K --nosignature "$dir"/*.rpm
done
cmp "$t/old.paths" "$t/new.paths"
cmp "$t/old.data" "$t/new.data"
rpm -U --test --notriggers new/*.rpm
rpmdb --exportdb >"$t/meta"
rpmdb --root "$r" --dbpath /var/lib/rpm --importdb <"$t/meta"
db -U --notriggers --replacepkgs old/*.rpm
db -V --noscripts $names
db -qa --qf "$qf"|sort |cmp - "$t/live"
if db -U --test new/backend.rpm >"$t/refusal" 2>&1;then exit 19;fi
grep -q 'qt5-qtsensors-plugin-sensorfw = ' "$t/refusal"
echo 'refused=plugin-only'
echo "paths=$(wc -l < "$t/old.paths")|only_change=$plugin"
db -U --test --notriggers new/*.rpm
db -U --notriggers new/*.rpm
db -V --noscripts $names
db -qa --qf "$qf"|sort >"$t/future"
db -q --qf "$qf" $names|sort >"$t/upgraded"
rpm -qp --qf "$qf" new/*.rpm|sort |cmp - "$t/upgraded"
grep -vFxf "$t/upgraded" "$t/future" > "$t/other"
grep -vFxf "$t/expected" "$t/live" |cmp - "$t/other"
[ "$(wc -l < "$t/other")" = 795 ]
echo "updated=$(sha256sum "$t/future"|cut -c1-64)|unrelated=795"
echo "d9c3e8dcb7d1f349f2c22d2f20492fbf0004a068f32085afb563b4fcadbf30ee  $r$plugin"|sha256sum -c -
cp "$r$plugin" ./from-rpm.so
db -U --oldpackage --test --notriggers old/*.rpm
db -U --oldpackage --notriggers old/*.rpm
db -V --noscripts $names
db -qa --qf "$qf"|sort|cmp - "$t/live"
cmp "$r$plugin" "$plugin"
rpm -qa --qf "$qf"|sort|cmp - "$t/live"
echo 'qt_transaction=pass|reverted=798|pre=executed|live_root=unchanged'
