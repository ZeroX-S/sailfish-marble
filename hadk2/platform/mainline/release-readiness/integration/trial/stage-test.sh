#!/bin/sh
set -eu
bb(){ /bin/busybox "$@"; }
. /guard
[ ! -e /dev ] && [ ! -e /proc/1 ] && [ ! -e /sys ] && [ ! -e /run ] && [ ! -e /home ]
trial_args
rc=0
trial_files /sysroot ||rc=$?
echo "release_guard=$rc|profile=9|files=86|links=15"
if [ "$rc" = 13 ];then
  bb stat -c '%n %u:%g:%a:%h:%s' ALL_NAMES
fi
[ "$rc" = 0 ]
bb rm /sysroot/etc/systemd/system/marble-ab-mark-successful.service.d/99-offline-trial.conf
rc=0;trial_files /sysroot ||rc=$?
[ "$rc" = 12 ]
echo 'missing_hold=refused|code=12|target_programs_started=0'
