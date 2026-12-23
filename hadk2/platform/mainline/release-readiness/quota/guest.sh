#!/bin/busybox sh
# The synthetic test volume is the only device exposed to this guest.
set -eu
b(){ /bin/busybox "$@"; }
[ "$$" = 1 ]
b mount -t proc proc /proc
b mount -t sysfs sysfs /sys
b mount -t devtmpfs devtmpfs /dev
[ "$(b tr -d '\000' </proc/device-tree/compatible)" = linux,dummy-virt ]
b grep -qw marble_quota_lab=1 /proc/cmdline
[ "$(b uname -r)" = 7.2.8-marble-hadk2 ]
[ "$(b ls /sys/class/net)" = lo ]
[ ! -e /dev/sda ] && [ ! -e /dev/kgsl-3d0 ] && [ ! -e /dev/block ] ||exit 7
finish(){
 rc=$?
 trap - EXIT
 if [ "$rc" != 0 ];then b dmesg |b tail -8;fi
 echo "quota_rc=$rc"
 b poweroff -f
}
trap finish EXIT
for n in 1 2 3 4;do [ -b /dev/vda ] && break; b sleep 1;done
echo "test_disk=$(b cat /sys/block/vda/serial)|sectors=$(b cat /sys/block/vda/size)"
[ "$(b cat /sys/block/vda/serial)" = marble-quota-virt ]
[ "$(b cat /sys/block/vda/size)" = 1048576 ]
stage=$(b cat /stage)
echo "quota_lab=$stage|kernel=$(b uname -r)"
b mount -t ext4 -o rw,nodev,nosuid,noexec,usrquota /dev/vda /home
b grep -F '/dev/vda /home ext4 rw,' /proc/mounts
if [ "$stage" = create ];then
 b mkdir /home/defaultuser
 b chmod 1777 /home/defaultuser
fi
/guest-policy "$stage"
b sync
b umount /home
echo 'unmount=pass'
