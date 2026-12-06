#!/bin/busybox sh
# SPDX-License-Identifier: GPL-2.0-or-later
set -eu
bb=/bin/busybox
if [ "${1:-}" = --version ]; then
    printf '%s\n' 'Stage 3A userdata handoff witness'
    exit
fi
[ "$$" -eq 1 ]
[ "$($bb uname -r)" = 5.10.245-gki-g992742f9cdcc ]
[ "$($bb cat /run/marble-slot-suffix)" = _a ]
[ "$($bb cat /run/marble-root-mode)" = userdata ]
[ "$($bb cat /etc/marble-userdata-root)" = marble-userdata-v5 ]
[ ! -e /.marble-userdata-incomplete ]
[ -s /usr/share/marble-hal/marble-hal.erofs ]
[ -f /var/lib/marble-efs-approved-backup/COMPLETE ]
$bb awk '$5 == "/" && $6 ~ /^rw,/ && $0 ~ / - ext4 \/dev\/sd/ {n++} END {exit n != 1}' /proc/self/mountinfo
grep -qx ID=sailfishos /etc/sailfish-release
printf '%s\n' second_boot=pass\|pid=1\|slot=_a\|rootfs=ext4,rw\|release=5.3.0.22 > /dev/console
$bb sync
$bb poweroff -f
