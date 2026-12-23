#!/bin/sh
set -eu

report=${MARBLE_HALIUM_WITNESS_REPORT:-}
if [ -n "$report" ]; then
    exec >"$report" 2>&1
    IFS= read -r witness_boot_id < /proc/sys/kernel/random/boot_id
    printf 'marble_halium_witness=starting|boot_id=%s\n' "$witness_boot_id"
fi

finish()
{
    code=$?
    if [ "$code" -ne 0 ]; then
        printf 'marble_halium_sailfish_systemd=blocked|rc=%s\n' "$code"
        /usr/bin/systemctl --no-pager status mount-android.service droid-hal-init.service || :
        [ ! -r /run/marble-halium/lxc.log ] || cat /run/marble-halium/lxc.log
        [ ! -r /run/marble-halium-getprop.log ] || cat /run/marble-halium-getprop.log
    fi
    if [ -n "$report" ]; then
        # Give the USB peer time to retrieve the terminal result before reset.
        sleep 12
    fi
    /usr/bin/systemctl --force --force reboot
}

trap finish EXIT
[ "$(readlink /proc/1/exe)" = /usr/lib/systemd/systemd ]
grep -qx 'ID=sailfishos' /etc/sailfish-release
expected_release=$(cat /marble-halium-qemu-release)
grep -Fxq "VERSION_ID=$expected_release" /etc/sailfish-release
printf 'marble_halium_sailfish_identity=ready|os=Sailfish-%s|pid1=systemd\n' "$expected_release"

[ "$(/usr/bin/systemctl is-active mount-android.service)" = active ]
[ "$(/usr/bin/systemctl is-active droid-hal-init.service)" = active ]
[ -S /dev/socket/property_service ]
api=
# The property socket appears before Android finishes mounting its runtime
# APEX. Wait for a real getprop invocation to succeed.
set -- /usr/bin/lxc-attach --clear-env -n android -- /system/bin/getprop ro.build.version.sdk
if [ -n "$report" ]; then
    set -- /marble-net/.watchdog/busybox timeout 2 "$@"
fi
for attempt in 1 2 3 4 5 6 7 8 9 10 11 12; do
    if api=$("$@" </dev/null 2>/run/marble-halium-getprop.log); then
        break
    fi
    if [ -n "$report" ]; then
        android_pid=$(/usr/bin/lxc-info -n android -pH)
        printf 'marble_halium_getprop_retry|attempt=%s|android_pid=%s\n' "$attempt" "$android_pid"
        for path in /system/bin/getprop /system/bin/linker64 /apex/com.android.runtime/bin/linker64; do
            ls -ld "/proc/$android_pid/root$path" || :
        done
    fi
    sleep 1
done
[ "$api" = 32 ]
printf 'marble_halium_sailfish_android_api=32\n'

/usr/bin/systemctl stop droid-hal-init.service mount-android.service
[ "$(/usr/bin/systemctl show droid-hal-init.service -p ActiveState)" = ActiveState=inactive ]
[ "$(/usr/bin/systemctl show mount-android.service -p ActiveState)" = ActiveState=inactive ]
[ ! -e /run/marble-halium ]
while read -r name original; do
    [ "$(cat "/proc/sys/$name")" = "$original" ]
done < /run/marble-halium-qemu-sysctls
cd /var/lib/lxc/android
sha256sum -c /etc/marble-halium/images.sha256
printf 'marble_halium_sailfish_systemd=ready|vendor=real|rollback=verified\n'
