#!/bin/busybox sh
# Extra rdinit for a disk-only local QEMU guest. Never included in board artifacts.
set -eu
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
bb() { /bin/busybox "$@"; }
bb mount -t proc proc /proc
bb mount -t sysfs sysfs /sys
bb mount -t devtmpfs devtmpfs /dev
bb grep -qw 'marble_rescue_lab=1' /proc/cmdline
[ "$(bb tr -d '\000' < /proc/device-tree/compatible)" = linux,dummy-virt ]
[ ! -e /dev/kgsl-3d0 ] && [ ! -e /dev/block ] || exit 9
[ ! -d /sys/class/udc/a600000.usb ]
echo "guest_kernel=$(bb uname -r)"
for m in dummy_hcd cdc-acm usbnet cdc_ether;do bb insmod "/lab/$m.ko";done
[ "$(bb ls /sys/class/udc)" = dummy_udc.0 ] || exit 13
printf 'udcs=dummy_udc.0\n'
for app in udhcpc udhcpd timeout ip insmod blockdev;do bb --list|bb grep -Fxq "$app" || echo "missing_applet=$app";done
[ -d /sys/class/udc/dummy_udc.0 ]
# The guest has no outside endpoint. An unrelated ephemeral test identity
# exists only in this guest's memory. No client secret is copied into it.
case "$(bb cat /lab/scenario)" in
 nofs|noinit|noexec|nosfos|wrongrelease|noabi|badabi|badinit|noloader) bb sh /lab/prepare-missing;;
esac
umask 077
/bin/dropbearmulti dropbearkey -t ed25519 -f /lab/test-id >/dev/null 2>&1
/bin/dropbearmulti dropbearkey -y -f /lab/test-id |bb grep '^ssh-ed25519 ' > /root/.ssh/authorized_keys
[ -s /root/.ssh/authorized_keys ]
bb chmod 600 /root/.ssh/authorized_keys
cd /
bb umount /dev
bb mknod -m 666 /dev/null c 1 3
bb umount /sys
bb umount /proc
/bin/busybox sh /lab/watch </lab/watch &
exec /bin/busybox sh /init
