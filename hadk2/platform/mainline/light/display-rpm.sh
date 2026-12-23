#!/bin/sh
# Only under the private PID and mount namespace. Export the already installed
# file into the adjacent private test stage, then undo before running it.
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
name=adaptation-marble-mce-display
cfg=/usr/lib/systemd/system/mce.service.d
exe=/usr/libexec/marble-als/mce
obj=/usr/lib64/marble-als/display.so
over=$cfg/98-marble-display.conf
[ ! -e "$r$over" ] && [ ! -e "$obj" ] && [ ! -L "$obj" ] && [ ! -L "$over" ] && [ ! -e "$over" ] ||exit 47
[ ! -e "$r/dev/snd" ] && [ ! -e "$r/sys" ] && [ ! -e "$r/run" ] ||exit 48
mkdir -p "$r$cfg" "$r/usr/libexec/marble-als"
chmod 755 "$r$cfg"
cp -p "$exe" "$r$exe"
cp -p "$cfg/99-marble-light.conf" "$r$cfg/"
rpm -q --qf '%{NAME}|%{NEVRA}\n' mce adaptation-marble-sensorfw-als
[ "$(rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}' display.rpm)" = "$name-1.122.7-2.aarch64|2c2c89528272bbe6ed9bf48c037e1128f34931c7" ]
rpm -K --nosignature display.rpm
echo '90add40ee10646d448c267239a30541002109e71e16abf93a89a91d4d5f0c05c  display.rpm'|sha256sum -c -
qf='%{NEVRA}|%{SHA1HEADER}\n'
rpm -qa --qf "$qf"|sort > "$t/live"
echo "87cd69b756c38152156a1c8c2e55d65eb102439e4995365f0136f17bc860c965  $t/live"|sha256sum -c -
rpm -i --test --notriggers display.rpm
rpmdb --exportdb > "$t/headers"
rpmdb --root "$r" --dbpath /var/lib/rpm --importdb <"$t/headers"
db(){
 [ "$r" = "$PWD/isolated/root" ] && [ "$(findmnt -nro FSTYPE --target "$r")" = tmpfs ] ||exit 51
 /usr/libexec/marble-official/busybox timeout -k 1 13 rpm --root "$r" --dbpath /var/lib/rpm "$@"
}
db -qa --qf "$qf" |sort|cmp - "$t/live"
echo '# private failure' >>"$r$cfg/99-marble-light.conf"
if db -i --notriggers display.rpm >"$t/refused" 2>&1;then exit 52;fi
grep -F '99-marble-light.conf: FAILED' "$t/refused"
[ ! -e "$r$over" ] && [ ! -e "$r$obj" ] ||exit 55
db -qa --qf "$qf"|sort|cmp - "$t/live"
cp -p "$cfg/99-marble-light.conf" "$r$cfg/"
db -i --notriggers display.rpm
db -V --noscripts "$name"
echo "cf66b2a0dec88b72131f7ac84cf0fdc25af8aca3a402170bb2192b909591bcb8  $r$obj
19c6a08aca4757ce259c811915a79c380e0ee4f8a9b74d78f95fa08ada4d4577  $r$over"|sha256sum -c -
[ "$(stat -c %u:%g:%a "$r$obj")" = 0:0:755 ]
[ "$(stat -c %u:%g:%a "$r$over")" = 0:0:644 ]
grep -Fx "BindReadOnlyPaths=-$obj:/usr/lib64/mce/modules/display.so" "$r$over"
cp "$r$obj" ./display.so
db -qa --qf "$qf" |sort >"$t/installed"
[ "$(wc -l < "$t/installed")" = 799 ]
grep -v "^$name-" "$t/installed"|cmp - "$t/live"
echo "private_header=$(sha256sum "$t/installed"|cut -c1-64)"
db -e --test --notriggers "$name"
db -e --notriggers "$name"
[ ! -e "$r$over" ] && [ ! -e "$r$obj" ] ||exit 53
db -qa --qf "$qf" |sort|cmp - "$t/live"
rpm -qa --qf "$qf" |sort|cmp - "$t/live"
echo 'isolated_transaction=passed|scripts=1|rollback=798|wrong_base=refused|phone_installed=0'
