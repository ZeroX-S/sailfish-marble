#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$$" = 1 ]
case "$PWD" in /run/marble-usbcc.????????) ;; *)exit 42;;esac
bb=/usr/libexec/marble-official/busybox
mount --make-rprivate /
"$bb" hostname marble-ram
mkdir root
mount -t tmpfs -o size=448m,nodev,nosuid,mode=0700 tmpfs root
r=$PWD/root
mkdir "$r/tree" "$r/changes" "$r/work"
t=$r/tree
bind_ro(){
 mkdir -p "$t/$1"
 mount --bind "/$1" "$t/$1"
 mount -o remount,bind,ro,nodev,nosuid "$t/$1"
}
umask 022
for part in bin sbin lib usr/sbin usr/share/misc;do bind_ro "$part";done
for part in lib64 usr/bin usr/lib64 usr/lib/rpm;do
 name=$(echo "$part" | tr / _)
 mkdir -p "$t/$part" "$r/changes/$name" "$r/work/$name"
 mount -t overlay -o "lowerdir=/$part,upperdir=$r/changes/$name,workdir=$r/work/$name,nosuid,nodev" overlay "$t/$part"
done
mkdir -p "$t"/tmp "$t"/sys "$t"/proc "$t"/etc "$t"/run "$t"/root "$t"/dev "$t"/home "$t"/build "$t"/var/tmp
mount -t proc proc -o ro,nosuid,nodev,noexec "$t/proc"
for n in zero null random urandom;do touch "$t/dev/$n";mount --bind "/dev/$n" "$t/dev/$n";done
cp /etc/sailfish-release "$t/etc/"
printf '%s\n' 'root:x:0:0:root:/root:/bin/sh' >"$t/etc/passwd"
printf '%s\n' 'root:x:0:' >"$t/etc/group"
for pkg in tools/*.rpm;do
 [ ! -L "$pkg" ] && [ -f "$pkg" ]
 rpm2cpio "$pkg" > "$r/in.cpio"
 (cd "$t"; "$bb" cpio -idu < "$r/in.cpio")
 rm "$r/in.cpio"
done
cp -R source/. "$t/build/"
cp compile.sh "$t/build/"
echo "toolchain_filesystem=$(df -Pk "$r"|awk 'END{print $2,$3,$4}')"
env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C TZ=UTC HOME=/root chroot "$t" /usr/sbin/capsh --drop=all --no-new-privs --shell=/bin/sh -- /build/compile.sh
cp "$t/build/usb_moded" .
if [ -e "$t/build/usb_modes.rpm" ];then cp "$t/build/usb_modes.rpm" .;fi

