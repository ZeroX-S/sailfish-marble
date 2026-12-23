#!/bin/sh
# Run RPM in a disposable database and a private mount tree. All writes live
# on tmpfs. Only the audited observer's preinstall script is executed.
set -eu
case "$PWD" in /run/marble-temp-rpm.????????) ;;*)exit 31;;esac
[ "$$" = 1 ] && [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
grep -Eq '^Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
mount --make-rprivate /
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022
bb=/usr/libexec/marble-official/busybox
w=$PWD
root=$w/root
mkdir "$root"
mount -t tmpfs -o mode=0755,nodev,nosuid,size=208m tmpfs "$root"
[ "$(findmnt -nro FSTYPE --mountpoint "$root")" = tmpfs ]
mkdir -p "$root"/var/lib/rpm "$root"/etc "$root"/dev "$root"/tmp "$root"/run "$root"/var/tmp "$root"/scratch
for f in /bin /sbin /lib /lib64 /usr;do
 [ -d "$f" ] && [ ! -L "$f" ]
 mkdir "$root$f"
 mount --bind "$f" "$root$f"
 mount -o remount,bind,ro,nodev,nosuid "$root$f"
done
# Only the private directory containing the observer is writable, never /usr on the phone.
mkdir "$root/scratch/modules"
mount --bind "$root/scratch/modules" "$root/usr/lib64/dsme"
[ "$(findmnt -nro FSTYPE --mountpoint "$root/usr/lib64/dsme")" = tmpfs ]
for f in startup.so thermalmanager.so iphb.so;do cp "/usr/lib64/dsme/$f" "$root/usr/lib64/dsme/";done
for n in null zero random urandom;do
 touch "$root/dev/$n"
 mount --bind "/dev/$n" "$root/dev/$n"
done
printf 'root:x:0:0::/:/bin/false\n' >"$root/etc/passwd"
printf 'root:x:0:\n' >"$root/etc/group"
[ ! -e "$root/run/dbus" ] && [ ! -e "$root/sys" ] && [ ! -e "$root/proc" ] && [ ! -e "$root/home" ]
name=adaptation-marble-dsme-temperature
cfg=/etc/dsme/modules.conf
obs=/usr/lib64/dsme/marble-thermal.so
qf='%{NEVRA}|%{SHA1HEADER}\n'
db(){
 [ "$root" = "$w/root" ] && [ "$(findmnt -nro FSTYPE --mountpoint "$root")" = tmpfs ]
 case "$1" in
   -q|-qa|-V) ;;
   -U) set -- "$@" --notriggers ;;
   *)exit 45;;
 esac
 "$bb" timeout -k 1 18 rpm --root "$root" --dbpath /var/lib/rpm "$@"
}
dbset(){
 db -qa --qf "$qf"|sort > check
 [ "$(wc -l < check)" = 795 ]
}
"$bb" timeout -k 1 15 rpmdb --exportdb > headers
"$bb" timeout -k 1 15 rpmdb --root "$root" --dbpath /var/lib/rpm --importdb < headers
dbset
cmp initial check
db -U --replacepkgs --noscripts "$w/base.rpm"
db -V --noscripts "$name"
dbset; cmp initial check
echo "mount_view=private|headers=795|rpm_db=$(chroot "$root" /usr/bin/rpm --eval '%{_dbpath}')"
check_pair(){
 [ "$(db -q --qf '%{NEVRA}|%{SHA1HEADER}' "$name")" = "$1" ]
 echo "$2  $root$obs" |sha256sum -c -
 cmp "$root$cfg" "$cfg"
 [ ! -e "$root/usr/lib64/dsme/marble-iphb.so" ]
 db -V --noscripts "$name"
 echo "check_pair=$1"
}
base="$name-0.1-1.aarch64|10e017bcaa57913de104a7eafcd8c84771331eb8"
new="$name-0.1-1.current2.aarch64|69853de64eb4718c820424c11c37cc44e3dbd58d"
oldhash=53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225
check_pair "$base" "$oldhash"
if db -U --test "$w/hadk2.rpm" > inactive 2>&1;then exit 54;fi
grep -Fq 'kernel-uname-r(7.2.8-marble-hadk2)' inactive
echo 'guard=wrong_abi_refused'
# Negative upgrade: a changed, RPM-owned configuration must be kept.
cp "$root$cfg" "$w/saved"
printf '# local edit\n' >> "$root$cfg"
cp "$root$cfg" "$w/changed"
if db -U "$w/phone.rpm" > reject 2>&1;then exit 55;fi
grep -E 'scriptlet|%pre' reject |head -4
grep -q 'scriptlet' reject
cmp "$root$cfg" "$w/changed"
[ "$(sha256sum "$root$obs"|cut -d' ' -f1)" = "$oldhash" ]
dbset; cmp initial check
echo 'guard=modified_retained|pre=executed|headers=795'
cp "$w/saved" "$root$cfg"
db -U --test "$w/phone.rpm"
db -U "$w/phone.rpm"
check_pair "$new" 7c383b5c841016c065de7a3e45784153f68f7905ebd15e4ef277e74a39049919
dbset
grep -Fxv "$base" initial > unaffected
grep -Fxv "$new" check > changed-set
[ "$(wc -l < unaffected)" = 794 ] && [ "$(wc -l < changed-set)" = 794 ] ||exit 59
cmp unaffected changed-set
echo 'upgrade=pass|real_pre=1|changed=1|triggers=disabled'
db -U --oldpackage --test "$w/base.rpm"
db -U --oldpackage "$w/base.rpm"
check_pair "$base" "$oldhash"
dbset;cmp initial check
echo 'downgrade=pass|real_pre=1|restored=795|triggers=disabled'
