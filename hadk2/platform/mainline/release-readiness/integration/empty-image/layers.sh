#!/bin/sh
# A second overlay uses the real published v9 tree as a read-only source.
# Neither its configuration nor the second layer survives the trial.
set -eu
[ "$$" = 1 ] && [ "$(findmnt -nro FSTYPE --mountpoint "$vroot")" = overlay ]
c=$w/check
mkdir -p "$c/bin" "$c/ns" "$c/run" "$c/proc/device-tree/chosen" "$c/sysroot"
cp "$bb" "$c/bin/busybox";chmod 700 "$c/bin/busybox"
cp guard publish storage-init publish-test.sh "$c/"
cp cmdline "$c/proc/cmdline"
cp bootargs "$c/proc/device-tree/chosen/bootargs"
mount -t proc -o ro,subset=pid,nosuid,nodev,noexec proc "$c/ns"
ln -s /ns/self/mounts "$c/proc/mounts"
ln -s /ns/self "$c/proc/self"
mount -t tmpfs -o mode=0755,size=16m,nosuid,nodev tmpfs "$c/run"
mkdir -m700 "$c/run/marble-trial" "$c/run/marble-trial/source"
src=$c/run/marble-trial/source
mount -t tmpfs -o mode=0700,size=4m,nosuid,nodev tmpfs "$src"
mkdir -m755 "$src/marble-trial9"
mount --bind "$vroot" "$src/marble-trial9"
mount -o remount,bind,ro,nodev,nosuid,noexec "$src/marble-trial9"
mount -o remount,ro,nodev,nosuid,noexec "$src"
env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C chroot "$c" /bin/busybox sh /publish-test.sh
system=$c/sysroot
[ "$(findmnt -nro FSTYPE --mountpoint "$system")" = overlay ]
mount -t proc -o ro,subset=pid,nosuid,nodev,noexec proc "$system/proc"
mount -t tmpfs -o mode=0700,size=1m,nosuid,nodev,noexec tmpfs "$system/dev"
touch "$system/dev/null";mount --bind /dev/null "$system/dev/null"
mount -o move "$c/run" "$system/run"
cp storage test-storage.sh "$system/run/"
printf '%s\n' 'trial=9|storage=overlay|confirmation=held|profile=hardware_policy' > "$system/run/marble-trial/selected"
touch "$system/run/marble-hardware"
limited "$system" /bin/sh /run/test-storage.sh
# A real separate tmpfs at /home must violate the new storage proof.
mount -t tmpfs -o mode=0700,size=1m,nodev,nosuid,noexec tmpfs "$system/home"
rc=0
limited "$system" /bin/sh -c '. /run/storage;marble_trial_layout /home home' ||rc=$?
[ "$rc" = 34 ] ||exit 85
umount "$system/home"
mount --bind "$system/home" "$system/home"
rc=0
limited "$system" /bin/sh -c '. /run/storage;marble_trial_layout /home home' ||rc=$?
[ "$rc" = 35 ] ||exit 86
umount "$system/home"
echo 'foreign_home=denied|other_tmpfs=34|same_fs_bind=35'
limited "$system" /bin/sh -c '. /run/storage;marble_trial_layout /home home'
. "$base/configure.sh"
umount "$system/proc"
umount -R "$system/dev"
umount "$system/run"
umount "$system"
umount "$c/ns"
[ ! -e "$vroot/usr/libexec/marble-official/trial-mounts.awk" ]
(cd "$vroot"; "$bb" sha256sum -s -c "$base/after.sha256")
echo 'overlay_update=withdrawn|retained_root_digests=86'
