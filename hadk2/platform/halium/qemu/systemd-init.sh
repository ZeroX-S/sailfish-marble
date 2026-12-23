#!/bin/sh
set -eu
export PATH=/usr/bin:/usr/sbin:/bin:/sbin

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev
mount -t tmpfs -o mode=0755,nosuid,nodev tmpfs /run
touch /run/marble-halium-enable /run/marble-halium-dedicated-kernel
for name in kernel/kptr_restrict vm/mmap_rnd_bits vm/mmap_rnd_compat_bits; do
    printf '%s %s\n' "$name" "$(cat "/proc/sys/$name")" >> /run/marble-halium-qemu-sysctls
done
exec /usr/lib/systemd/systemd --system --unit=marble-halium-qemu.target
