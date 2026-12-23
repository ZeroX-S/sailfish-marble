#!/bin/busybox sh
# Only runs as the fixture PID 1 in the isolated synthetic-disk VM.
set -eu
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
. /lab/disk-check
[ "$$" = 1 ]
finish(){
    rc=$?
    trap - EXIT
    echo "fixture_result=$rc"
    bb sync
    bb poweroff -f
}
bb mount -t devtmpfs devtmpfs /dev
bb mount -t proc proc /proc
bb mount -t sysfs sysfs /sys
bb mount -t tmpfs tmpfs /run
bb grep -qw marble_offline=1 /proc/cmdline
[ "$(bb tr -d '\000' </proc/device-tree/compatible)" = linux,dummy-virt ]
trap finish EXIT
for i in 1 2 3 4 5;do
    if [ -b /dev/sda33 ] && [ -b /dev/vda ];then break;fi
    bb sleep 1
done
guard_disk
[ "$(bb cat /sys/block/vda/size)" = 4718592 ]
[ "$(bb cat /sys/block/vda/ro)" = 1 ]
step=$(bb cat /lab/step)
echo "lab_step=$step"
write_source(){
    [ "$(bb blockdev --getsize64 "$1")" = 2415919104 ]
    bb dd if=/dev/vda of="$1" bs=1M count=2304
    bb sync
    h=$(digest "$1")
    [ "$h" = "$(bb cat /lab/expected)" ]
    echo "copy_verified=$h"
}
case "$step" in
 install)
    lvm pvcreate "$pv"
    lvm vgcreate sailfish "$pv"
    lvm lvcreate -L 2304M -n root sailfish
    lvm lvcreate -L 64M -n home sailfish
    lvm vgmknodes sailfish
    /bin/mke2fs -q -t ext4 "$home"
    bb mount -t ext4 "$home" /sysroot
    bb mkdir /sysroot/retained
    echo 'marble-lab-home-v1' > /sysroot/retained/marker
    bb umount /sysroot
    write_source "$root"
    check_home
    ;;
 stage)
    activate
    check_home
    [ -b "$root" ] && [ ! -e "$saved" ] && [ ! -e "$new" ] || exit 11
    lvm lvcreate -L 2304M -n next sailfish
    lvm vgmknodes sailfish
    write_source "$new"
    ;;
 gap|switch)
    activate
    check_home
    [ -b "$root" ] && [ -b "$new" ] && [ ! -e "$saved" ] || exit 12
    lvm vgchange -an sailfish
    lvm lvrename sailfish root previous
    if [ "$step" = switch ];then lvm lvrename sailfish next root;fi
    echo "transition=$step|previous=preserved"
    ;;
 damage)
    activate
    check_home
    [ -b "$root" ] && [ -b "$saved" ] && [ ! -e "$new" ] || exit 13
    [ "$(digest "$root")" = "$(bb cat /lab/expected)" ]
    bb mount -t ext4 -o noexec,nodev,nosuid "$root" /sysroot
    dep=/sysroot/lib/modules/7.2.8-marble-hadk2/modules.dep
    [ "$(digest "$dep")" = 9216fbd353e6d3c06af0aad313a316b71925c03292738c3ed7299970c47356df ]
    echo 'fixture mismatched ABI' > "$dep"
    bb umount /sysroot
    echo 'injected=bad-module-index|target=lab8'
    ;;
 audit)
    activate
    check_home
    [ -b "$root" ] && [ ! -e "$saved" ] && [ -b /dev/mapper/sailfish-rejected ] || exit 14
    bb blockdev --setro "$root"
    h=$(digest "$root")
    [ "$h" = "$(bb cat /lab/expected)" ]
    echo "rollback_root=$h"
    bb mount -t ext4 -o ro,noload,noexec,nosuid,nodev /dev/mapper/sailfish-rejected /sysroot
    bb grep -Fxq 'fixture mismatched ABI' /sysroot/lib/modules/7.2.8-marble-hadk2/modules.dep
    bb umount /sysroot
    echo 'audit=pass|rejected=isolated|data=preserved'
    ;;
 *) exit 15;;
esac
bb sync
lvm vgchange -an sailfish
echo "completed=$step"
