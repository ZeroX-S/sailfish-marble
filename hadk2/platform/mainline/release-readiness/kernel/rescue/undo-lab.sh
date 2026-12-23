#!/bin/busybox sh
# Only the RAM guest receives this command and the generated one-off key.
# No mode, disk or volume name can be passed from outside the lab.
set -eu
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
. /lab/disk-check
guard_disk
bb grep -qw 'marble_rescue_lab=1' /proc/cmdline
[ -d /sys/module/dummy_hcd ]
[ -n "${SSH_CONNECTION:-}" ]
[ ! -e /dev/vda ]
[ ! -e /run/marble-protection-failed ]
[ ! -e /run/marble-hardware ]
if bb grep -q ' /sysroot ' /proc/mounts;then exit 51;fi
case "$(bb cat /lab/scenario):$(bb cat /run/marble-recovery-reason)" in
 gap:root-lv-missing)
    [ ! -b "$root" ] && [ -b "$new" ] || exit 52
    which=gap;other=$new;;
 damage:root-abi-digest)
    [ -b "$root" ] && [ ! -b "$new" ] || exit 53
    which=damage;other=$root;;
 *) exit 54;;
esac
for p in "$pv" "$saved" "$home" "$other";do
    [ -b "$p" ]
    [ "$(bb blockdev --getro "$p")" = 1 ]
done
[ "$(bb blockdev --getsize64 "$saved")" = 2415919104 ]
[ "$(bb blockdev --getsize64 "$other")" = 2415919104 ]
echo "rollback_preflight=$which|protected=4"
check_home
h=$(digest "$saved")
[ "$h" = bfeb1cd52d97d8103e8af9b5f153f704d0098bb9661d1b1036a139e18d8fbea8 ]
echo "validated_previous=$h"
# The LVM metadata transaction is separate from the read-only rescue path.
# Only a verified virtual disk may be returned to read-write state.
lvm vgchange -an sailfish
bb blockdev --setrw "$pv"
if [ "$which" = damage ];then
    lvm lvrename sailfish root rejected
fi
lvm lvrename sailfish previous root
bb sync
bb blockdev --setro "$pv"
[ "$(bb blockdev --getro "$pv")" = 1 ]
echo "rollback_committed=$which|root=restored|pv=ro"
