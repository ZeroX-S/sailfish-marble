#!/bin/sh
set -eu
bb(){ /bin/busybox "$@"; }
. /guard
. /publish
rescue(){ echo "refused=$1";exit 67; }
[ ! -e /dev/sda ] && [ ! -e /home ] && [ ! -e /sys ]
bb sh -n /storage-init
trial_args
trial_overlay ||exit 72
trial_files /sysroot
marble_publish_trial ||exit 73
[ ! -e /sysroot/etc/hostname ] && [ ! -L /sysroot/etc/hostname ]
. /early
[ "$(bb cat /sysroot/etc/hostname)" = marble ]
echo preserve > /sysroot/etc/hostname
. /early
[ "$(bb cat /sysroot/etc/hostname)" = preserve ]
bb rm /sysroot/etc/hostname
. /early
[ "$(bb cat /sysroot/etc/hostname)" = marble ]
echo 'volatile_profile=ready|hostname_seed=marble|retained=1|startup_applied=1'
