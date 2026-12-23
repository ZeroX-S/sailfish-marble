#!/bin/sh
set -eu
bb(){ /bin/busybox "$@"; }
. /guard
. /publish
[ ! -e /dev/sda ] && [ ! -e /dev/block ] && [ ! -e /home ] && [ ! -e /sys ]
bb sh -n /storage-init
trial_args
trial_overlay || { rc=$?;echo "trial_overlay=$rc";exit 80; }
trial_files /sysroot
echo 'test_layer=selected|old_guard=passed'
# Before the first replacement, damage a same-length gate. Verify no other
# file was changed, restore the pristine input, then exercise the real path.
p=/sysroot/usr/libexec/marble-official/assert-lv
bb cp -p "$p" /run/saved
printf X |bb dd bs=1 count=1 conv=notrunc of="$p" 2>/run/dd.log
rc=0;marble_publish_trial ||rc=$?
echo "publication_corrupt=$rc"
[ "$rc" = 67 ] ||{ bb awk '$5=="/sysroot" || $5=="/run"' /proc/self/mountinfo;exit 81; }
bb cp -p /run/saved "$p"
trial_files /sysroot
marble_publish_trial ||{ rc=$?;echo "publication_error=$rc";exit 82; }
rc=0;marble_publish_trial ||rc=$?
[ "$rc" = 63 ]
echo "publication=verified|duplicate=$rc"
