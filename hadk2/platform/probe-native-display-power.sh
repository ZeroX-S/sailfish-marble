#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox
test -x "$bb"
test -r /etc/sailfish-release
test "$#" -eq 1 || test "$#" -eq 2
test "$(cat /proc/sys/kernel/random/boot_id)" = "$1"
app=$("$bb" pidof lipstick)
panel=/sys/class/backlight/panel0-backlight
connector=/sys/class/drm/card0-DSI-1
atomic=${MARBLE_REQUIRE_ATOMIC_PANEL_POWER:-0}
kms_log=/marble-net/www/lipstick-client.log
test "$atomic" = 0 || { test "$atomic" = 1 && test -r "$kms_log"; }
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
config=/system/osso/dsm/display

mce()
{
    method=$1
    shift
    dbus-send --system --reply-timeout=2000 --print-reply --dest=com.nokia.mce \
        /com/nokia/mce/request "com.nokia.mce.request.$method" "$@"
}

get_config()
{
    mce get_config "string:$config/$1" | awk '/variant/ {print $NF; exit}'
}

set_config()
{
    mce set_config "string:$config/$1" "variant:$2" | grep -q 'boolean true'
}

never=$(get_config display_never_blank)
suspend=$(get_config autosuspend_policy)
brightness=$(get_config display_brightness)
als=$(get_config als_autobrightness)
test -n "$never" && test -n "$suspend" && test -n "$brightness" && test -n "$als"

restore()
{
    mce req_display_state_on >/dev/null 2>&1 || :
    set_config display_brightness "int32:$brightness" || :
    set_config als_autobrightness "boolean:$als" || :
    set_config display_never_blank "int32:$never" || :
    set_config autosuspend_policy "int32:$suspend" || :
}
trap restore EXIT
trap 'exit 1' INT TERM

sample()
{
    state=$(mce get_display_status | awk -F'"' '/string/ {print $2}')
    dpms=$(cat "$connector/dpms")
    level=$(cat "$panel/brightness")
    power=$(cat "$panel/bl_power")
    current=$("$bb" pidof lipstick)
    test "$current" = "$app"
}

wait_panel()
{
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
        sample || return 1
        if [ "$1" = on ] && [ "$state:$power" = on:0 ] && [ "$level" -gt 0 ] &&
            { [ "$atomic" = 1 ] || [ "$dpms" = On ]; }; then
            return 0
        fi
        if [ "$1" = off ] && [ "$state:$power:$level" = off:4:0 ] &&
            { [ "$atomic" = 1 ] || [ "$dpms" = Off ]; }; then
            return 0
        fi
        sleep 1
    done
    printf 'marble_panel=failed|expected=%s|mce=%s|dpms=%s|brightness=%s|bl_power=%s\n' \
        "$1" "$state" "$dpms" "$level" "$power" >&2
    return 1
}

record()
{
    printf 'marble_panel=%s|mce=%s|dpms=%s|brightness=%s|bl_power=%s|lipstick_pid=%s\n' \
        "$1" "$state" "$dpms" "$level" "$power" "$app"
}

next_power_line()
{
    if [ "$atomic" = 1 ]; then
        printf '%s\n' "$(($(wc -l < "$kms_log") + 1))"
    else
        printf '%s\n' 0
    fi
}

verify_atomic_power()
{
    test "$atomic" = 1 || return 0
    case "$1" in
        off) want='state=off\|lp=[1-9][0-9]*\|.*\|fb=0\|retire=signaled' ;;
        on) want='state=on\|lp=0\|.*\|fb=[1-9][0-9]*\|retire=signaled' ;;
    esac
    tail -n +"$2" "$kms_log" | grep -E "^marble_kms_power=committed\|$want\$"
}

# Keep the USB session usable while testing the display transitions independently.
set_config autosuspend_policy int32:0
mce req_display_state_on >/dev/null
wait_panel on
record baseline
set_config als_autobrightness boolean:false
initial=$level
if [ "$brightness" -gt 50 ]; then percentage=35; else percentage=65; fi
expected=$(($(cat "$panel/max_brightness") * percentage / 100))
set_config display_brightness "int32:$percentage"
for _ in 1 2 3 4 5; do
    sample
    if [ "$level" -ge $((expected - 2)) ] && [ "$level" -le $((expected + 2)) ]; then break; fi
    sleep 1
done
test "$level" != "$initial"
test "$level" -ge $((expected - 2)) && test "$level" -le $((expected + 2))
record "brightness-$percentage"
set_config display_brightness "int32:$brightness"
set_config display_never_blank int32:0

for cycle in 1 2; do
    line=$(next_power_line)
    mce req_display_state_off >/dev/null
    wait_panel off
    verify_atomic_power off "$line"
    record "off-$cycle"
    line=$(next_power_line)
    mce req_display_state_on >/dev/null
    wait_panel on
    verify_atomic_power on "$line"
    record "on-$cycle"
done
if [ "$#" -eq 2 ]; then
    key=
    for event in /sys/class/input/event*/device/name; do
        [ -r "$event" ] || continue
        IFS= read -r name < "$event"
        if [ "$name" = pmic_pwrkey ]; then
            device=${event%/device/name}
            key="/dev/input/${device##*/}"
            break
        fi
    done
    test -c "$key"
    line=$(next_power_line)
    "$2" "$key"
    wait_panel off
    verify_atomic_power off "$line"
    record key-off
    line=$(next_power_line)
    "$2" "$key"
    wait_panel on
    verify_atomic_power on "$line"
    record key-on
    printf 'marble_powerkey=ready|source=pmic_pwrkey|path=evdev-injection\n'
fi
printf 'marble_display_power=ready|cycles=2|lipstick_pid=%s\n' "$app"
