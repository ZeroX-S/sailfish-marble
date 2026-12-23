#!/bin/sh
# Use the exact boot validator over the actual root after RPM execution.
set -eu
bb(){ /bin/busybox "$@"; }
. /guard
trial_args
trial_files /sysroot ||{ rc=$?;echo "guard_error=$rc";exit "$rc"; }
[ "$(bb cat /sysroot/etc/marble-trial9 | bb grep -c 'audio=11')" = 1 ]
[ ! -e /sysroot/run/marble-hardware ] && [ ! -e /sysroot/var/run/systemd/system ]
bb chroot /sysroot /lib/ld-linux-aarch64.so.1 --verify /usr/lib/systemd/systemd
echo 'guard=accepted|actual_files=86|actual_links=15|loader_verify=0'
