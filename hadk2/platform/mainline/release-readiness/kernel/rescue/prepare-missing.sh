#!/bin/busybox sh
# Executes only in the non-networked dummy-controller lab with its generated
# 3 GiB GPT fixture. The scratch disk is in QEMU snapshot mode throughout.
set -eu
bb(){ /bin/busybox "$@"; }
[ "$(bb tr -d '\000' < /proc/device-tree/compatible)" = linux,dummy-virt ]
bb grep -qw 'marble_rescue_lab=1' /proc/cmdline
bb grep -q MARBLEVIRT01 /sys/block/sda/device/vpd_pg80
[ "$(bb cat /sys/block/sda/size)" = 6291456 ]
[ "$(bb cat /sys/block/sda/queue/logical_block_size)" = 4096 ]
bb grep -Fxq PARTNAME=userdata /sys/class/block/sda33/uevent
[ -e /sys/module/dummy_hcd ] && [ ! -e /dev/kgsl-3d0 ] ||exit 10
bb mount -t tmpfs tmpfs /run
/bin/lvm pvcreate --devices /dev/sda33 /dev/sda33
/bin/lvm vgcreate --devices /dev/sda33 sailfish /dev/sda33
/bin/lvm lvcreate --devices /dev/sda33 -L 192M -n root sailfish
if [ "$(bb cat /lab/scenario)" = badabi ];then
 for vol in home previous;do
  /bin/lvm lvcreate --devices /dev/sda33 -L 32M -n "$vol" sailfish
 done
fi
/bin/lvm vgmknodes --devices /dev/sda33 sailfish
[ "$(bb cat /sys/block/dm-0/dm/name)" = sailfish-root ]
mode=$(bb cat /lab/scenario)
if [ "$mode" != nofs ];then
 /bin/mke2fs -q -t ext4 /dev/mapper/sailfish-root
 bb mount -t ext4 /dev/mapper/sailfish-root /sysroot
 bb mkdir -p /sysroot/etc /sysroot/usr/lib/systemd
 bb cp /etc/sailfish-release /sysroot/etc/sailfish-release 2>/dev/null ||bb cp /etc/os-release /sysroot/etc/sailfish-release
 target=/sysroot/usr/lib/systemd/systemd
 case "$mode" in
  noinit) ;;
  noexec) bb cp /usr/lib/systemd/systemd "$target";bb chmod 644 "$target";;
  nosfos) bb cp /usr/lib/systemd/systemd "$target";echo ID=fixture > /sysroot/etc/sailfish-release;;
  wrongrelease) bb cp /usr/lib/systemd/systemd "$target";echo ID=sailfishos > /sysroot/etc/sailfish-release;echo VERSION_ID=0 >>/sysroot/etc/sailfish-release;;
  noabi) bb cp /usr/lib/systemd/systemd "$target";;
  badabi|badinit|noloader)
   bb cp /usr/lib/systemd/systemd "$target"
   dep=/sysroot/lib/modules/7.2.8-marble-hadk2
   bb mkdir -p "$dep"
   if [ "$mode" = badabi ];then
    echo 'different kernel' > "$dep/modules.dep"
   else
    bb cp /lab/modules.dep "$dep/modules.dep"
   fi
   [ "$mode" != badinit ] || printf 'bad' >> "$target";;
  *) exit 11;;
 esac
 bb sync
 bb umount /sysroot
fi
/bin/lvm vgchange -an --devices /dev/sda33 sailfish
bb umount /run
echo "fixture_vg=prepared|mode=$mode"
