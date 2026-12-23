#!/bin/bash
# Verify an upgrade/downgrade of the private renderer against a duplicate
# of the integrated 795-package offline database with all dependencies on.
set -euo pipefail
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
[[ "$PWD" = /var/tmp/marble-kabi.*/frames/turnip ]]
if [ "$(id -u)" -ne 0 ];then
 exec sudo -n timeout -k 3 70 unshare -mnpif --kill-child /bin/bash "$0"
fi
[ "$$" = 1 ] ||exit 3
mount --make-rprivate /
base=$(realpath ../../integration/revision2/lab8)
[ -d "$base" ] && [ ! -e "$base/usr/libexec/marble-turnip" ]
w=$(mktemp -d "$PWD/trial.XXXXXXXX")
trap 'umount "$w" >/dev/null 2>&1 || :;rmdir "$w"' EXIT
# The original root stays read only. RPM and all cache writes go only to
# a temporary upper directory. No service, Android filesystem or network.
store=$(mktemp -d "$PWD/cow.XXXXXXXX")
trap 'umount "$w" >/dev/null 2>&1 || :;rmdir "$w";rm -rf -- "$store"' EXIT
mkdir "$store"/{upper,work}
mount -t overlay overlay -o "lowerdir=$base,upperdir=$store/upper,workdir=$store/work" "$w"
trap 'umount -R "$w";rmdir "$w";rm -rf -- "$store"' EXIT
mount -t tmpfs -o nosuid,nodev tmpfs "$w/run"
mount -t tmpfs -o nosuid tmpfs "$w/dev"
mount -t proc -o nosuid,noexec,nodev proc "$w/proc"
for i in null urandom random zero;do
 touch "$w/dev/$i"
 mount --bind "/dev/$i" "$w/dev/$i"
done
[ "$(findmnt -rn -o FSTYPE --target "$w")" = overlay ]
pkg=adaptation-marble-private-turnip
echo "0a2e9bdffd86fd28fe5d84920ba86543da904230765d7b483b0632fa3eebb067  rpm1/$pkg-26.1.0-1.aarch64.rpm"|sha256sum -c -
echo "3ecde7d0cbdd362d288ab38696a4b32d5a01671ae02a5ca85b1980142103ec75  rpm4/$pkg-26.1.0-2.aarch64.rpm"|sha256sum -c -
cp rpm1/*.rpm rpm4/*.rpm "$w/run/"
chroot "$w" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin SYSTEMD_OFFLINE=1 LC_ALL=C /bin/sh -s <<'TRIAL'
set -eu
cd /run
n=adaptation-marble-private-turnip
root=/usr/libexec/marble-turnip
rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' |sort > pre
[ "$(wc -l < pre)" = 795 ]
rpm -q kernel-adaptation-halium-marble-hadk2 adaptation-marble-mce-memory libhybris
systemfiles(){
 sha256sum /usr/lib64/libEGL.so.1 /usr/lib64/libGLESv2.so.2 /usr/lib64/libgralloc.so.1 /usr/lib64/libhybris-platformcommon.so.1
}
systemfiles > initial
for rel in 1 2 1;do
 target=$n-26.1.0-$rel.aarch64
 rpm -U --oldpackage --test "$target.rpm"
 rpm -U --oldpackage "$target.rpm"
 [ "$(rpm -q "$n")" = "$target" ]
 rpm -V --noscripts "$n"
 (cd "$root";sha256sum -c SHA256SUMS >/dev/null)
 systemfiles |cmp - initial
 rpm -V --noscripts libhybris libhybris-libEGL libhybris-libGLESv2
 echo "overlay_verify=$rel|graphics_owners=unchanged"
done
rpm -e --test "$n"
rpm -e "$n"
[ ! -e "$root" ] && [ ! -L "$root" ] ||exit 5
rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort > post
cmp pre post
systemfiles |cmp - initial
echo 'offline_rpm_pair=pass|headers=795|upgrade=1|downgrade=1|removed=1'
TRIAL
