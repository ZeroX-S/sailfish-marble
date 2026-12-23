#!/bin/sh
set -eu
export PATH=/bin:/usr/bin
export LD_LIBRARY_PATH=/usr/lib64

finish()
{
    code=$?
    if [ "$code" -ne 0 ]; then
        printf 'marble_halium_qemu=blocked|rc=%s\n' "$code"
        [ ! -r /run/marble-halium/lxc.log ] || cat /run/marble-halium/lxc.log
        [ ! -r /run/marble-halium/android-kmsg ] || cat /run/marble-halium/android-kmsg
        [ ! -r /run/marble-halium-getprop.log ] || cat /run/marble-halium-getprop.log
    fi
    /bin/busybox reboot -f
}

trap finish EXIT
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev
mount -t tmpfs tmpfs /run
mount -t cgroup2 none /sys/fs/cgroup
printf 'marble_halium_qemu=starting|kernel=%s\n' "$(uname -r)"

mode=$(cat /marble-halium-smoke-mode)
vendor=synthetic
if [ -r /marble-halium-vendor-source ]; then
    vendor=$(cat /marble-halium-vendor-source)
fi
touch /run/marble-halium-enable /run/marble-halium-dedicated-kernel
export NOTIFY_SOCKET=/run/halium-smoke-notified
/usr/bin/droid/marble-halium-mount.sh start
if [ "$mode" = gsi ]; then
    # Collect Android init's early logs in a file inside this QEMU guest.
    # The production device config does not share the kernel message device.
    touch /run/marble-halium/android-kmsg
    printf '%s\n' 'lxc.mount.entry = /run/marble-halium/android-kmsg dev/kmsg none bind,create=file 0 0' \
        >> /usr/share/marble-halium/android.conf
    for name in kernel/kptr_restrict vm/mmap_rnd_bits vm/mmap_rnd_compat_bits; do
        printf '%s %s\n' "$name" "$(cat "/proc/sys/$name")" >> /run/halium-smoke-sysctls
    done
fi
/usr/bin/droid/marble-halium-start.sh &
starter=$!
attempt=0
until [ -f "$NOTIFY_SOCKET" ]; do
    kill -0 "$starter"
    [ "$attempt" -lt 40 ]
    sleep 1
    attempt=$((attempt + 1))
done
[ -S /dev/socket/property_service ]
if [ "$mode" = binder-witness ]; then
    awk '$5 == "/run/marble-halium/binderfs" && / - binder / { found = 1 }
        END { exit !found }' /proc/self/mountinfo
    grep -Fx 'marble_halium_binder=ready|devices=3|pid=1' /dev/socket/marble_halium_binder_probe
else
    api=$(/bin/busybox timeout 5 lxc-attach --clear-env -n android -- /system/bin/getprop ro.build.version.sdk \
        </dev/null 2>/run/marble-halium-getprop.log)
    [ "$api" = 32 ]
    printf 'marble_halium_qemu_android_api=32\n'
fi

/usr/bin/droid/marble-halium-start.sh stop
wait "$starter"
/usr/bin/droid/marble-halium-mount.sh stop
if [ -f /run/halium-smoke-sysctls ]; then
    while read -r name original; do
        [ "$(cat "/proc/sys/$name")" = "$original" ]
    done < /run/halium-smoke-sysctls
fi
[ ! -e /run/marble-halium ]
cd /var/lib/lxc/android
sha256sum -c /etc/marble-halium/images.sha256
printf 'marble_halium_qemu=ready|mode=%s|vendor=%s|rollback=verified\n' "$mode" "$vendor"
