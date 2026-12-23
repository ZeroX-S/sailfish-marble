#!/bin/sh
# Build only the checked trial-control view on an overlay of the RPM scratch
# root. There is no mount of the host filesystem inside this test.
set -eu
umask 077
case "$PWD" in /run/mbl-rpm9.????????/ram/pkg) ;;*)exit 30;;esac
base=${PWD%/*}
src=$1
[ "$src" = "$base/private" ] && [ "$(readlink -f "$src")" = "$src" ] && [ "$(findmnt -rn -o TARGET --target "$src")" = "$base" ]
r=$base/lab
mkdir -p "$r/bin" "$r/proc/device-tree/chosen" "$r/sysroot" "$base/upper" "$base/work"
cp busybox "$r/bin/busybox"
chmod 700 "$r/bin/busybox"
cp guard stage-test "$r/"
cp cmdline "$r/proc/cmdline"
cp bootargs "$r/proc/device-tree/chosen/bootargs"
mount -t overlay -o "nodev,nosuid,noexec,lowerdir=$src,upperdir=$base/upper,workdir=$base/work" overlay "$r/sysroot"
[ "$(findmnt -rn -o FSTYPE --mountpoint "$r/sysroot")" = overlay ]
cd "$r/sysroot"
safe_parent(){
 case "$1" in /*|.|..|*//*|*/../*|../*|*/..|*/./*|./*|*/.) exit 32;;esac
 parent=${1%/*}
 while :;do
   [ ! -L "$parent" ] ||exit 33
   if [ -e "$parent" ];then [ -d "$parent" ] ||exit 34;fi
   case "$parent" in */*) parent=${parent%/*};;*)break;;esac
 done
}
for dir in dev proc sys run home;do
 [ ! -L "$dir" ] ||exit 31
 mkdir -p "$dir"
done
chmod 755 .
while read -r name;do
 [ ! -L "$name" ] && [ ! -e "$name" ] ||exit 35
 safe_parent "$name"
 mkdir -p "${name%/*}"
 cp "$base/pkg/config/$name" "$name"
 chmod 644 "$name"
done < "$base/pkg/regular"
while read -r name target; do
 [ ! -L "$name" ] && [ ! -e "$name" ] ||exit 35
 safe_parent "$name"
 mkdir -p "${name%/*}"
 ln -s "$target" "$name"
done < "$base/pkg/links"
cd "$base/pkg"
env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C chroot "$r" /bin/busybox sh /stage-test
umount "$r/sysroot"
[ ! -e "$src/etc/marble-trial9" ] && [ ! -e "$src/etc/systemd/system/marble-ab-mark-successful.service.d/99-offline-trial.conf" ]
[ -z "$(ls -A "$r/sysroot")" ]
echo 'profile_undo=verified|base_unmodified=1|overlay=removed'
