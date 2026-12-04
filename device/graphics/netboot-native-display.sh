#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox
modules=/usr/local/lib/marble-display-modules
release=$(uname -r)
firmware_timeout=/sys/class/firmware/timeout
original_timeout=
if [ -w "$firmware_timeout" ]; then
    IFS= read -r original_timeout < "$firmware_timeout"
    printf '1\n' > "$firmware_timeout"
fi
restore_timeout()
{
    if [ -n "$original_timeout" ]; then printf '%s\n' "$original_timeout" > "$firmware_timeout" || :; fi
}
trap restore_timeout EXIT
trap 'exit 1' INT TERM
mkdir -p /lib/modules /dev/dri
if [ ! -e "/lib/modules/$release" ]; then
    ln -s "$modules" "/lib/modules/$release"
fi
[ "$(readlink -f "/lib/modules/$release")" = "$modules" ]
while IFS= read -r driver; do
    if "$bb" modprobe "$driver"; then
        printf 'marble_display_driver=%s|loaded=yes\n' "$driver"
    else
        printf 'marble_display_driver=%s|loaded=no\n' "$driver"
    fi
done < "$modules/modules.load"

for _ in 1 2 3 4 5 6; do
    for device in /sys/class/drm/card[0-9]*/dev; do
        [ -r "$device" ] && break 2
    done
    sleep 1
done
drm_found=no
for device in /sys/class/drm/card[0-9]*/dev; do
    [ -r "$device" ] || continue
    IFS=: read -r major minor < "$device"
    card=${device%/dev}
    node="/dev/dri/${card##*/}"
    [ -c "$node" ] || "$bb" mknod "$node" c "$major" "$minor"
    if [ -f "$modules/test-scanout" ]; then
        /usr/local/libexec/probe-native-drm --scanout "$node" || :
    else
        /usr/local/libexec/probe-native-drm "$node" || :
    fi
    drm_found=yes
done
if [ "$drm_found" = no ]; then
    printf '%s\n' 'marble_drm=blocked|reason=no-physical-card'
fi

input_found=no
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    for event in /sys/class/input/event*; do
        [ -r "$event/device/name" ] || continue
        IFS= read -r name < "$event/device/name"
        case "$name" in
            *[Gg]oodix*|*[Ss]ynaptics*)
                absolute=$("$bb" cat "$event/device/capabilities/abs")
                printf 'marble_evdev=device|event=%s|name=%s|absolute_axes=%s\n' "${event##*/}" "$name" "$absolute"
                input_found=yes
                break 2
                ;;
        esac
    done
    sleep 1
done
printf 'marble_native_touch_enumerated=%s\n' "$input_found"
"$bb" dmesg | "$bb" grep -iE 'goodix|xiaomi.touch|synaptics|fts.*(touch|probe)|dsi_display.*(bind|failed)' |
    "$bb" tail -n 45 || :
