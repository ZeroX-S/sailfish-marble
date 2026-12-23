#!/bin/busybox sh
# Sourced only by the added test ramdisk. Never accept handset block devices.
bb(){ /bin/busybox "$@"; }
guard_disk(){
    [ "$(bb tr -d '\000' < /proc/device-tree/compatible)" = linux,dummy-virt ] || exit 41
    [ ! -e /dev/kgsl-3d0 ] && [ ! -e /dev/block ] && [ ! -e /dev/sdb ] || exit 42
    [ "$(bb cat /sys/block/sda/size)" = 12582912 ] || exit 43
    [ "$(bb cat /sys/block/sda/queue/logical_block_size)" = 4096 ] || exit 44
    bb grep -q MARBLEVIRT01 /sys/block/sda/device/vpd_pg80 || exit 45
    bb grep -Fxq PARTNAME=userdata /sys/class/block/sda33/uevent || exit 46
    [ "$(bb cat /sys/class/block/sda33/start)" = 2048 ] || exit 47
    echo 'disk_guard=pass|qemu=1|scsi=6GiB|logical=4096|partition=33'
}
pv=/dev/sda33
root=/dev/mapper/sailfish-root
home=/dev/mapper/sailfish-home
saved=/dev/mapper/sailfish-previous
new=/dev/mapper/sailfish-next
lvm(){
    cmd=$1;shift
    /bin/lvm "$cmd" --devices "$pv" "$@"
}
activate(){
    lvm vgchange -ay sailfish
    lvm vgmknodes sailfish
}
digest(){
    line=$(bb sha256sum "$1")
    echo "${line%% *}"
}
check_home(){
    [ -b "$home" ]
    [ "$(bb blockdev --getsize64 "$home")" = 67108864 ]
    bb blockdev --setro "$home"
    [ "$(bb blockdev --getro "$home")" = 1 ]
    got=$(digest "$home")
    if [ -n "$(bb cat /lab/home-sha)" ];then [ "$got" = "$(bb cat /lab/home-sha)" ];fi
    bb mount -t ext4 -o ro,noload,noexec,nodev,nosuid "$home" /sysroot
    bb grep -Fxq 'marble-lab-home-v1' /sysroot/retained/marker
    bb umount /sysroot
    echo "home_verified=$got"
}
