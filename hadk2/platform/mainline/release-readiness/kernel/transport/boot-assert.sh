#!/bin/sh
# QEMU-only target. Do not open a physical display, network or sound device.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
trap 'echo "guest_assert_rc=$?"' EXIT
[ "$(tr -d '\000' </proc/device-tree/compatible)" = linux,dummy-virt ]
grep -qw 'marble_offline=1' /proc/cmdline
[ ! -e /dev/kgsl-3d0 ] && [ ! -e /dev/snd ] || exit 3
[ "$(uname -r)" = 7.2.8-marble-hadk2 ]
echo "guest_kernel=$(uname -r)"
[ -f /run/marble-hardware ]
[ "$(cat /proc/1/comm)" = systemd ]
[ -b /dev/mapper/sailfish-root ]
# LVM activates volumes in varying order. Resolve the actual root mount.
dev=$(awk '$5 == "/" {print $3}' /proc/self/mountinfo)
[ -n "$dev" ] && [ -f "/sys/dev/block/$dev/dm/name" ] || exit 12
dm=$(readlink -f "/sys/dev/block/$dev")
[ "$(cat "$dm/dm/name")" = sailfish-root ]
[ "$(cat "$dm/dev")" = "$dev" ]
[ "$(ls "$dm/slaves")" = sda33 ]
[ "$(stat -Lc '%t:%T' /dev/mapper/sailfish-root)" = "$(printf '%x:%x' "${dev%:*}" "${dev#*:}")" ]
echo "mounted_root=${dm##*/}|name=sailfish-root|pv=sda33|dev=$dev"
[ "$(cat /sys/class/block/sda33/partition)" = 33 ]
grep -Fxq PARTNAME=userdata /sys/class/block/sda33/uevent
mount |grep ' on / type ext4 '
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "handoff=pass|vg=sailfish|lv=root|sda33=userdata|pid1=systemd|sfos=5.3.0.26"
rpm -qa --qf '%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\t%{SHA1HEADER}\n' >/run/packages
sort /run/packages > /run/sorted
cmp /run/sorted /marble-lab/installed.tsv
[ "$(wc -l </run/sorted)" -eq 795 ]
n=$(find /lib/modules/7.2.8-marble-hadk2 -type f -name '*.ko'|wc -l)
[ "$n" -eq 1393 ]
(cd /; /usr/libexec/marble-official/busybox sha256sum -s -c /usr/lib/marble-kernel/7.2.8-marble-hadk2/SHA256SUMS)
echo "15d14f2d20787b610509ed1fa8220021bc0c02b8af008061e6024313ae5a323b  /usr/lib64/libhybris-platformcommon.so.1.0.0" |sha256sum -c -
[ -w /sys/power/autosleep ] && [ -w /sys/power/wake_lock ] && [ -w /sys/power/wake_unlock ]
[ "$(cat /sys/power/autosleep)" = off ]
[ -f /usr/lib64/mce/modules/marble-mempsi.so ]
[ -f /usr/lib64/dsme/marble-thermal.so ]
[ -f /usr/lib64/marble-als/libalssensor-qt5.so ]
if [ -f /marble-lab/psi-assert ];then /bin/sh /marble-lab/psi-assert;fi
echo 'integrated_qemu=verified|packages=795|kernel_modules=1393|mce_pm=available|suspend_requested=0'
sync
