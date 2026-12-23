#!/bin/busybox sh
# RAM-only diagnostic entry. Never execute the installed system's init.
set -eu
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
bb() { /bin/busybox "$@"; }
bb mount -t devtmpfs devtmpfs /dev
bb mount -t proc proc /proc
bb mount -t sysfs sysfs /sys
bb mount -t tmpfs -o mode=0755,nosuid,nodev tmpfs /run
bb mkdir -p /run/marble-ssh
bb cp /etc/marble-rescue-host-key /run/marble-ssh/host-key
bb chmod 0600 /run/marble-ssh/host-key
bb cp /etc/marble-rescue-id /run/marble-readonly-rescue
if [ ! -d /sys/module/qcom_wdt ]; then
    bb insmod /android/marble-initrd/modules/qcom-wdt.ko ||
        printf 'readonly_rescue_watchdog=module-load-failed\n' > /run/marble-rescue-watchdog
fi
[ ! -d /sys/module/qcom_wdt ] || printf 'readonly_rescue_watchdog=loaded\n' > /run/marble-rescue-watchdog

readonly_root()
{
state=/run/marble-readonly-rescue-state
pv=/dev/sda33
clkscale=/sys/bus/platform/devices/1d84000.ufshc/clkscale_enable
[ ! -w "$clkscale" ] || printf '0\n' > "$clkscale"
attempt=0
while [ ! -b "$pv" ] && [ "$attempt" -lt 60 ]; do
    attempt=$((attempt + 1))
    bb sleep 1
done
if [ -b "$pv" ] && bb grep -Fxq PARTNAME=userdata /sys/class/block/sda33/uevent; then
    # Protect the underlying PV before LVM activation, including its home LV.
    if bb blockdev --setro "$pv" && [ "$(bb blockdev --getro "$pv")" = 1 ] &&
       bb timeout -k 2 12 /bin/lvm vgchange -ay --devices "$pv" sailfish &&
       bb timeout -k 2 8 /bin/lvm vgmknodes --devices "$pv" sailfish &&
       bb blockdev --setro /dev/mapper/sailfish-root &&
       [ "$(bb blockdev --getro /dev/mapper/sailfish-root)" = 1 ] &&
       bb mount -t ext4 -o ro,noload /dev/mapper/sailfish-root /sysroot; then
        printf 'readonly_rescue_root=ready|pv=sda33|pv_ro=1|lv=sailfish-root|lv_ro=1|mount=ro,noload|home=unmounted\n' > "$state"
    else
        printf 'readonly_rescue_root=blocked|reason=lvm-or-read-only-mount\n' > "$state"
    fi
else
    printf 'readonly_rescue_root=blocked|reason=userdata-not-found\n' > "$state"
fi
bb cat "$state" > /dev/kmsg
}
# Keep recovery access independent of storage readiness and LVM timeouts.
readonly_root > /run/marble-rescue-root-check.log 2>&1 &
# The existing recovery path loads only the verified USB/type-C modules and
# starts key-only Dropbear. It never starts Android, systemd, UI or audio.
exec /bin/busybox sh /recovery
