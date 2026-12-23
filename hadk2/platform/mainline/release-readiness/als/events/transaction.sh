#!/bin/sh
# No daemon access, host package transactions or USB/system configuration.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
[ "$$" -eq 1 ]
case "$PWD" in /run/marble-als-live.????????) ;; *)exit 18;;esac
mount --make-rprivate /
bb=/usr/libexec/marble-official/busybox
name=adaptation-marble-sensorfw-als
old="$name-0.15.3-1.aarch64"
new="$name-0.15.3-2.aarch64"
paired="$name-0.15.3-2.hadk2.5.aarch64"
cfg=/usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf
sensor=/usr/lib64/marble-als/libalssensor-qt5.so
qt=/usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so
[ ! -e "$qt" ] && [ ! -L "$qt" ]
[ "$(rpm -q "$name")" = "$old" ]
rpm -V --noscripts "$name"
sha256sum -c - <<'PINS'
6aa13852bdde1ec426edbf3463bd38be7475bd2d2f58e486cd6f8ccf018d25cf  current.rpm
e3d93725354bc6dc9e61ab5d7474912282182cf935333115cf899cc61f729284  hadk2.rpm
16eb517af3af8dff4cf7d1722a1d2af5723ab499a211f035f3006f5c22933e59  previous.rpm
PINS
[ "$(rpm -qp previous.rpm)" = "$old" ] && [ "$(rpm -qp current.rpm)" = "$new" ] && [ "$(rpm -qp hadk2.rpm)" = "$paired" ] || exit 19
for pkg in previous current hadk2;do
 rpm -K --nosignature "$pkg.rpm"
 [ -z "$(rpm -qp --triggers "$pkg.rpm")" ] ||exit 20
 rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}\n' "$pkg.rpm"
done
top=$PWD
t=$top/test-rpm
mkdir "$t"
[ "$(findmnt -nr -o FSTYPE --target "$t")" = tmpfs ]
mount -t tmpfs -o size=320m,nosuid,nodev,mode=0700 tmpfs "$t"
mkdir -p "$t/root" "$t/upper" "$t/work"
r=$t/root
for part in bin lib lib64 usr/bin;do
 mkdir -p "$r/$part"
 mount --bind "/$part" "$r/$part"
 mount -o remount,bind,ro,nodev,nosuid "$r/$part"
done
mkdir -p "$r/usr/lib64" "$r/dev" "$r/etc" "$r/var/lib/rpm" "$r$(dirname "$cfg")" "$r/tmp"
mount -t overlay -o "nodev,nosuid,lowerdir=/usr/lib64,upperdir=$t/upper,workdir=$t/work" overlay "$r/usr/lib64"
[ "$(findmnt -nr -o FSTYPE --mountpoint "$r/usr/lib64")" = overlay ]
for n in null zero urandom random;do touch "$r/dev/$n";mount --bind "/dev/$n" "$r/dev/$n";done
printf 'root:x:0:0::/:/bin/sh\n' >"$r/etc/passwd"
printf 'root:x:0:\n' >"$r/etc/group"
cp -p "$cfg" "$r$cfg"
[ ! -e "$r/run/dbus/system_bus_socket" ] && [ ! -e "$r/dev/sda" ] && [ ! -e "$r/sys" ]
qf='%{NEVRA}|%{SHA1HEADER}\n'
db(){
 [ "$(realpath "$r")" = "$top/test-rpm/root" ] ||exit 24
 [ "$(findmnt -nr -o FSTYPE --target "$r")" = tmpfs ] ||exit 25
 case "$1" in
  -qa|-q|-V) ;;
  -U) set -- "$@" --notriggers;;
  *) exit 26;;
 esac
 "$bb" timeout -k 2 15 rpm --root "$r" --dbpath /var/lib/rpm "$@"
}
rpm -qa --qf "$qf" |sort > "$t/original"
[ "$(wc -l < "$t/original")" = 795 ]
rpmdb --exportdb > "$t/db"
rpmdb --root "$r" --dbpath /var/lib/rpm --importdb < "$t/db"
db -qa --qf "$qf"|sort|cmp - "$t/original"
db -V --noscripts "$name"
live(){
 (cd "$r"
  for f in "$sensor" "$cfg";do
    [ -f ".$f" ] && [ ! -L ".$f" ] ||exit 28
    stat -c '%a %u %g %n' ".$f"
    sha256sum ".$f"
  done
 )
}
live > "$t/original-files"
if db -U --test hadk2.rpm > "$t/reject" 2>&1;then exit 29;fi
grep -F 'kernel-uname-r(7.2.8-marble-hadk2)' "$t/reject"
grep -F 'adaptation-marble-halium-sensors = 0.1-56.hadk2.2' "$t/reject"
echo 'wrong_abi=refused|driver_dependency=checked'
db -U --test current.rpm
db -U current.rpm
db -V --noscripts "$name"
[ "$(db -q "$name")" = "$new" ]
db -qa --qf "$qf"|sort > "$t/upgraded"
grep -v "^$name-" "$t/original" > "$t/unrelated"
grep -v "^$name-" "$t/upgraded"|cmp - "$t/unrelated"
cmp "$r$cfg" "$cfg"
for f in "$sensor" "$qt";do
 [ -f "$r$f" ] && [ ! -L "$r$f" ] && [ "$(stat -c %u:%g:%a "$r$f")" = 0:0:755 ] ||exit 33
 cp "$r$f" "$top/"
done
echo 'sensor_rpm=installed|scope=private|headers=795|unchanged=794|pre=executed|triggers=0'
db -U --oldpackage --test previous.rpm
db -U --oldpackage previous.rpm
db -V --noscripts "$name"
[ "$(db -q "$name")" = "$old" ] && [ ! -e "$r$qt" ] && [ ! -L "$r$qt" ] ||exit 36
db -qa --qf "$qf"|sort|cmp - "$t/original"
live|cmp - "$t/original-files"
rpm -qa --qf "$qf"|sort|cmp - "$t/original"
rpm -V --noscripts "$name"
[ ! -e "$qt" ] && [ ! -L "$qt" ]
echo 'sensor_rpm=restored|scope=private|headers=795|pre=executed|files=identical|live_unchanged=1'

