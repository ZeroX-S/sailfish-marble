#!/bin/sh
# Exercise the original vendor Audio HAL in the verified Marble RAM session.
set -eu

[ "$#" -eq 2 ] || { printf 'Usage: %s RUN_ID BOOT_ID\n' "$0" >&2; exit 2; }
run=$1
boot=$2
bb=/marble-net/.watchdog/busybox
config=/usr/share/marble-halium/android.conf
rc=/vendor/etc/init/android.hardware.audio.service_64.rc
binary=/vendor/bin/hw/android.hardware.audio.service_64
service=vendor.marble-audio-hal

fail()
{
    printf 'marble_halium_audio_factory=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$(cat /marble-net/mainline-identity)" = "$run physical marble" ] &&
    [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] &&
    [ "$(findmnt -nr -o FSTYPE --target /)" = tmpfs ] &&
    [ -f /marble-net/session-kept ] || fail ram-session
[ -x "$binary" ] && [ -f "$config" ] && [ ! -L "$config" ] || fail missing-vendor-service
declaration="service vendor.audio-hal $binary"
[ "$(grep -Fxc "$declaration" "$rc")" = 1 ] || fail unexpected-vendor-rc
grep -Fq "service 'vendor.audio-hal' overrides another service across the treble boundary" \
    /marble-net/android-kmsg/capture || fail vendor-service-collision-not-observed

services() { "$bb" timeout -k 2 48 systemctl "$@"; }
android() { "$bb" timeout -k 2 9 lxc-attach -n android --clear-env -- "$@" </dev/null; }
usb() { [ "$(cat /sys/class/udc/a600000.usb/state)" = configured ]; }
usb || fail usb-control
work=$(mktemp -d /run/marble-audio-hal.XXXXXX)
changed=no
restore()
{
    result=$?
    trap - EXIT HUP INT TERM
    restored=0
    if [ "$changed" = yes ]; then
        services stop droid-hal-init.service mount-android.service || restored=1
        cp -p -- "$work/original.conf" "$config" || restored=1
        services start droid-hal-init.service || restored=1
        cmp -s "$work/original.conf" "$config" || restored=1
    fi
    usb || restored=1
    printf 'marble_halium_audio_cleanup|probe_exit=%s|restore_exit=%s\n' "$result" "$restored"
    if [ "$restored" != 0 ]; then result=1; fi
    exit "$result"
}
trap restore EXIT
trap 'exit 1' HUP INT TERM

awk -v stock="$declaration" -v alias="service $service $binary" '
    $0 == stock { print alias; renamed=1; next }
    renamed && /^[[:space:]]+override[[:space:]]*$/ { next }
    /^[[:alpha:]]/ { renamed=0 }
    { print }
' "$rc" > "$work/audio.rc"
chmod 0644 "$work/audio.rc"
cp -p -- "$config" "$work/original.conf"
cp -p -- "$config" "$work/candidate.conf"
printf 'lxc.mount.entry = %s/audio.rc %s none bind,ro 0 0\n' "$work" "${rc#/}" >> "$work/candidate.conf"

services stop droid-hal-init.service mount-android.service
[ "$(lxc-info -n android -sH)" = STOPPED ] && [ ! -e /run/marble-halium ] || fail stop-container
changed=yes
cp -p -- "$work/candidate.conf" "$config"
services start droid-hal-init.service
android /system/bin/setprop ctl.start "$service" || fail start-vendor-service

factory=
pid=
confirmed=no
for _ in 1 2 3 4 5 6 7 8; do
    registered=$(android /system/bin/lshal list -i 2>/dev/null |
        grep -E '^android\.hardware\.audio@[0-9]+\.[0-9]+::IDevicesFactory/default$' || :)
    current=$(android /system/bin/getprop "init.svc_debug_pid.$service" || :)
    if [ -n "$registered" ] && [ -n "$current" ] && [ "$current" = "$pid" ]; then
        confirmed=yes
        factory=$registered
        break
    fi
    if [ -n "$registered" ]; then pid=$current; else pid=; fi
    sleep 1
done
state=$(android /system/bin/getprop "init.svc.$service" || :)
printf 'marble_halium_audio_init|service=%s|state=%s\n' "$service" "$state"
if [ -r /proc/asound/cards ]; then cat /proc/asound/cards; fi
if [ -r /sys/kernel/debug/devices_deferred ]; then
    grep -Ei 'sound|lpass|gpr|codec' /sys/kernel/debug/devices_deferred || :
fi
android /system/bin/logcat -b all -d -t 3000 > "$work/logcat" 2>&1 || :
grep -Ei 'audio.service|IDevicesFactory|PalApi|audio.*(ENOENT|not found|cannot open|failure)|Abort message| F DEBUG' \
    "$work/logcat" | tail -64 || :
grep -Ei 'marble-audio-hal|android.hardware.audio.service_64' /marble-net/android-kmsg/capture | tail -14 || :
[ "$state" = running ] && [ "$confirmed" = yes ] || fail vendor-factory-not-stable
usb || fail usb-control-after-audio-start
printf '%s\n' "$factory"
printf 'marble_halium_audio_factory=ready|scope=stock-hidl-registration\n'
