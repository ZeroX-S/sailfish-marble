#!/bin/sh
set -eu

test "$#" -eq 1
test "$(id -u)" -eq 0
test "$(cat /proc/sys/kernel/random/boot_id)" = "$1"
grep -Fxq ID=sailfishos /etc/sailfish-release
test -e /etc/marble-native-base-only
work=/marble-net/www
direct=/run/marble-user/direct-kms
probe=/usr/local/libexec/probe-native-touch
test -x "$probe"
grep -Fqx 'marble_direct_kms=ready|owner=lipstick|backend=eglfs-kms|renderer=turnip|touch=passed' "$work/direct-kms-status"

lipstick=$(pidof lipstick)
if pidof jolla-settings >/dev/null; then exit 1; fi
touch=
for event in /sys/class/input/event*/device/name; do
    [ -r "$event" ] || continue
    if grep -Fxq goodix_ts "$event"; then
        event_path=${event%/device/name}
        touch=/dev/input/${event_path##*/}
        break
    fi
done
test -c "$touch"

state()
{
    grep 'marble_native_lipstick_state|' "$work/lipstick-client.log" | tail -1
}

wait_state()
{
    for _ in 1 2 3 4 5 6 7 8; do
        if state | grep -Fq "$1"; then return 0; fi
        test "$(pidof lipstick)" = "$lipstick"
        sleep 1
    done
    return 1
}

dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request \
    com.nokia.mce.request.req_display_state_on >/dev/null
sleep 2
if state | grep -Fq 'screenLocked=true'; then
    "$probe" "$touch" 63 535 825 535
    wait_state 'home=true|screenLocked=false'
fi
if ! state | grep -Fq 'launcherActive=true|launcherShown=true'; then
    "$probe" "$touch" 500 997 500 225
    wait_state 'launcherActive=true|launcherShown=true'
fi

printf 'marble_base_settings_tap=starting|boot_id=%s\n' "$1"
"$probe" "$touch" 73 68
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    if pidof jolla-settings >/dev/null; then break; fi
    test "$(pidof lipstick)" = "$lipstick"
    sleep 1
done
test -n "$(pidof jolla-settings)"
settings=$(pidof jolla-settings)
sleep 2
test "$(pidof jolla-settings)" = "$settings"
test "$(pidof lipstick)" = "$lipstick"
test "$(cat /proc/sys/kernel/random/boot_id)" = "$1"
test ! -e "$direct/4.capture"
touch "$direct/4.capture"
for _ in 1 2 3 4 5 6; do [ ! -s "$direct/direct-4.png" ] || break; sleep 1; done
/marble-gpu/bin/check-visible-png "$direct/direct-4.png"
cp "$direct/direct-4.png" "$work/display-base-settings.png"
test "$(sha256sum "$work/display-base-settings.png" | cut -d ' ' -f 1)" != \
    "$(sha256sum "$work/display-direct-launcher.png" | cut -d ' ' -f 1)"
printf 'marble_base_settings_tap=ready|boot_unchanged=1|lipstick_unchanged=1|settings_pid=%s\n' "$settings"
