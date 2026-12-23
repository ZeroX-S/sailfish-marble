#!/bin/busybox sh
# QEMU virt temporary files only. Never run on the handset.
set -eu
b(){ /bin/busybox "$@"; }
b mount -t proc proc /proc
b mount -t devtmpfs devtmpfs /dev
b mount -t sysfs sysfs /sys
[ "$$" = 1 ]
[ "$(b tr -d '\000' </proc/device-tree/compatible)" = linux,dummy-virt ]
b grep -qw marble_fs_lab=1 /proc/cmdline
[ ! -b /dev/sda ] && [ ! -e /dev/kgsl-3d0 ] && [ ! -e /dev/block ] || exit 9
done_test(){
 rc=$?
 trap - EXIT
 if [ "$rc" != 0 ];then b dmesg|b tail -17;fi
 echo "fs_rc=$rc"
 b poweroff -f
}
trap done_test EXIT
[ "$(b uname -r)" = 7.2.8-marble-hadk2 ]
[ "$(b ls /sys/class/net)" = lo ]
echo "kernel=$(b uname -r)|external_network=0"
phase=$(b cat /phase)
echo "phase=$phase"
hasfs(){ b awk -v fs="$1" '$NF==fs {n++} END{exit n!=1}' /proc/filesystems; }
for f in btrfs f2fs nfs nfs4 ext4 vfat;do hasfs "$f";echo "builtin=$f";done
for f in udf cifs exfat ntfs3;do if hasfs "$f";then exit 18;fi;done
while read -r mod;do
 b insmod "/modules/$mod.ko"
 [ -e "/sys/module/$mod" ]
 echo "loaded=$mod"
done </order
for f in udf cifs smb3 exfat ntfs3 fuse;do hasfs "$f";echo "registered=$f";done
[ -c /dev/cuse ] && [ -c /dev/fuse ] || exit 19
echo 'special_files=cuse,fuse'
for count in 1 2 3 4 5;do
 [ -b /dev/vdg ] && break
 b sleep 1
done
[ "$(b ls -1d /sys/block/vd* |b wc -l)" -eq 7 ]
for f in btrfs f2fs udf exfat ntfs3 vfat ext4;do
 node=
 for d in /sys/block/vd?;do
    if [ "$(b cat "$d/serial")" = "marble-test-$f" ];then
      [ -z "$node" ];node=/dev/${d##*/}
      [ "$(b cat "$d/size")" = 524288 ]
      [ "$(b cat "$d/ro")" = 0 ]
    fi
 done
 [ -b "$node" ]
 echo "testing=$f|node=$node"
 opts=nodev,nosuid,noexec
 [ "$f" != udf ] || opts=$opts,bs=512
 case "$phase" in
 write)
    b mount -t "$f" -o "rw,$opts" "$node" /mnt
    b grep -F "$node /mnt $f rw," /proc/mounts
    [ ! -e /mnt/check ] && [ ! -e /mnt/item ] ||exit 25
    b mkdir /mnt/check
    b cp /probe /mnt/item
    b mv /mnt/item /mnt/check/data.bin
    b cmp /probe /mnt/check/data.bin
    b sync;;
 read|clean)
    ro=ro
    if [ "$phase" = clean ];then ro=rw;fi
    b mount -t "$f" -o "$ro,$opts" "$node" /mnt
    b grep -F "$node /mnt $f $ro," /proc/mounts
    b cmp /probe /mnt/check/data.bin
    if [ "$phase" = read ];then
      if b touch /mnt/denied 2>/reject;then exit 27;fi
      b grep -Fiq 'read-only file system' /reject
      [ ! -e /mnt/denied ]
      echo "denied=$f"
    fi;;
 *)exit 29;;
 esac
 value=$(b sha256sum /mnt/check/data.bin)
 [ "${value%% *}" = "$(b cat /sha)" ]
 if [ "$phase" = clean ];then
    b rm /mnt/check/data.bin
    b rmdir /mnt/check
    b sync
 fi
 b umount /mnt
 if [ "$phase" = clean ];then
    b mount -t "$f" -o "ro,$opts" "$node" /mnt
    b grep -F "$node /mnt $f ro," /proc/mounts
    [ ! -e /mnt/check ] && [ ! -e /mnt/item ] && [ ! -e /mnt/denied ] ||exit 33
    b umount /mnt
 fi
 echo "verified=$f|phase=$phase|sha=${value%% *}"
done
if b grep -q ' /mnt ' /proc/mounts;then exit 34;fi
echo 'lab=ok|filesystems=7|remote_mounts=0'
