#!/bin/sh
# Observe Goodix without grabbing or injecting input, optionally checking Settings foregrounding.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_phone_graphics_touch=blocked|reason=%s\n' "$1" >&2
    exit 1
}

goodix_interrupts()
{
    awk '
        $1 ~ /^[0-9]+:$/ && $NF == "goodix-berlin" {
            irq = $1
            sub(/:$/, "", irq)
            for (i = 2; i <= NF && $i ~ /^[0-9]+$/; i++) total += $i
            lines++
        }
        END { if (lines == 1) printf "%s %.0f\n", irq, total }
    ' "$1"
}

decode_events()
{
    # AArch64 input_event has two 64-bit time fields, then type, code and value.
    size=$(wc -c < "$1")
    [ "$((size % 24))" = 0 ] || fail partial-input-event
    hexdump -v -e '12/2 "%u " "\n"' "$1" | awk '
        BEGIN { slot = 0 }
        {
            type = $9; code = $10; value = $11 + 65536 * $12
            if (value >= 2147483648) value -= 4294967296
        }
        type == 3 && code == 47 { slot = value }
        type == 3 && code == 57 && value >= 0 {
            starts++
            tracking[slot] = 1; x[slot] = y[slot] = sampled[slot] = 0
        }
        type == 3 && code == 53 && tracking[slot] { x[slot] = 1 }
        type == 3 && code == 54 && tracking[slot] { y[slot] = 1 }
        type == 3 && code == 57 && value == -1 {
            releases++
            if (tracking[slot]) {
                if (sampled[slot]) release_pending++
                delete tracking[slot]
            }
        }
        type == 0 && code == 0 {
            reports++
            complete += release_pending; release_pending = 0
            for (active in tracking) {
                if (x[active] && y[active] && !sampled[active]) {
                    sampled[active] = 1
                    positioned++
                }
            }
        }
        type == 0 && code == 3 { dropped = 1 }
        END {
            printf "marble_phone_graphics_touch_events|events=%d|complete_contacts=%d|syn_dropped=%d\n", NR, complete, dropped
            printf "marble_phone_graphics_touch_protocol|reports=%d|tracking_starts=%d|positioned=%d|tracking_releases=%d\n", reports, starts, positioned, releases
            exit !(complete && !dropped)
        }'
}

mode=${1:-}
case "$mode:$#" in
    --decode:2) [ -f "$2" ] || fail missing-capture; decode_events "$2"; exit ;;
    --hardware:1|--hardware:2)
        seconds=${2:-60}
        case "$seconds" in [5-9]|[1-9][0-9]|1[01][0-9]|120) ;; *) fail invalid-duration ;; esac ;;
    --device-node:2|--device-node:3|--settings:2|--settings:3)
        seconds=${3:-12}
        case "$seconds" in [5-9]|[12][0-9]|30) ;; *) fail invalid-duration ;; esac ;;
    --halium-settings:2|--halium-settings:3)
        seconds=${3:-60}
        case "$seconds" in [5-9]|[1-9][0-9]|1[01][0-9]|120) ;; *) fail invalid-duration ;; esac ;;
    *) printf 'Usage: %s --hardware [SECONDS]\n       %s --device-node|--settings GRAPHICS_RUN_DIRECTORY [SECONDS]\n       %s --halium-settings BOOT_ID [SECONDS]\n       %s --decode AARCH64_INPUT_CAPTURE\n' "$0" "$0" "$0" "$0" >&2; exit 2 ;;
esac
[ "$(id -u)" = 0 ] && [ "$(uname -m):$(uname -r)" = aarch64:7.2.8 ] &&
    [ -f /run/marble-halium-dedicated-kernel ] &&
    [ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ] || fail require-marble-development-root
root=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
case "$mode:$root" in
    --halium-settings:/dev/loop[0-9]*' ext4'|--hardware:/dev/loop[0-9]*' ext4')
        read -r _ profile board < /marble-net/mainline-identity || fail boot-profile
        [ "$profile:$board" = physical:marble ] && [ -s /marble-net/sidecar-root ] ||
            fail require-marble-sidecar-root ;;
    --halium-settings:*) fail require-marble-sidecar-root ;;
    *' tmpfs') ;;
    *) fail require-marble-ram-root ;;
esac
tr '\000' '\n' < /sys/firmware/devicetree/base/compatible | grep -Fxq xiaomi,marble || fail unexpected-board

goodix_name='Goodix Berlin Capacitive TouchScreen'
if [ "$mode" = --hardware ] || [ "$mode" = --halium-settings ]; then
    device=
    for entry in /sys/class/input/event*; do
        [ -r "$entry/device/name" ] || continue
        grep -Fxq "$goodix_name" "$entry/device/name" || continue
        [ -z "$device" ] || fail multiple-goodix-event-nodes
        device=/dev/input/${entry##*/}
    done
    [ -n "$device" ] || fail goodix-event-node-missing
else
    run=$(readlink -f "$2")
    case "$run" in /run/marble-phone-graphics.??????) ;; *) fail invalid-graphics-run-directory ;; esac
    [ -f "$run/result.log" ] || fail graphics-run-not-ready
    pid=$(sed -n 's/^marble_phone_graphics_lipstick=ready|pid=\([0-9]*\)|.*/\1/p' "$run/result.log")
    device=$(sed -n 's/^marble_phone_graphics_lipstick=ready|.*|touch_device=\([^|]*\)|.*/\1/p' "$run/result.log")
    case "$device" in /dev/input/event*) ;; *) fail invalid-touch-node ;; esac
    case "${device#/dev/input/event}" in ''|*[!0-9]*) fail invalid-touch-node ;; esac
    [ -n "$pid" ] || fail lipstick-not-running
    [ "$(readlink "/proc/$pid/exe")" = /usr/bin/lipstick ] || fail lipstick-not-running
    [ -S "$run/session/runtime/wayland-0" ] || fail missing-live-wayland-socket
fi
[ -c "$device" ] || fail not-marble-goodix
input_class=/sys/class/input/${device##*/}
grep -Fxq "$goodix_name" "$input_class/device/name" || fail not-marble-goodix
input_path=$(readlink -f "$input_class/device") || fail goodix-parent-unavailable
spi_device=$(dirname "$(dirname "$input_path")")
spi_driver=$(readlink "$spi_device/driver") || fail not-marble-goodix-spi
[ "${spi_driver##*/}" = goodix-berlin-spi ] || fail not-marble-goodix-spi
spi_controller=$(dirname "$(dirname "$(dirname "$spi_device")")")
busybox=/marble-net/.watchdog/busybox
[ -x "$busybox" ] || fail missing-capture-tools
command -v hexdump >/dev/null || fail missing-capture-tools

bus_reply()
{
    dbus-send --system --print-reply --reply-timeout=1500 "$@"
}

compositor_pid()
{
    bus_reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.GetConnectionUnixProcessID \
        string:org.nemomobile.compositor | awk '$1 == "uint32" { print $2 }'
}

top_window_pid()
{
    bus_reply --dest=org.nemomobile.compositor / org.nemomobile.compositor.privateTopmostWindowProcessId |
        awk '$1 == "int32" { print $2 }'
}

halium_display_session()
{
    android_pid=$(lxc-info -n android -pH)
    case "$android_pid" in ''|*[!0-9]*) return 1 ;; esac
    [ "$android_pid" -gt 1 ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$requested_boot" ] &&
        systemctl is-active --quiet droid-hal-init.service &&
        grep -Fxq "marble_halium_hwc_probe=ready|scope=binder-gralloc-hwc2-mode-adreno-egl-goodix|boot_id=$requested_boot|android_pid=$android_pid" /run/marble-hwc2-session/proof &&
        [ -S /run/display/wayland-0 ]
}

live_panel()
{
    connector=
    for node in /sys/class/drm/card*-DSI-*; do
        [ -r "$node/status" ] && [ "$(cat "$node/status")" = connected ] || continue
        grep -Fxq 1080x2400 "$node/modes" || continue
        [ -z "$connector" ] || return 1
        connector=$node
    done
    [ -n "$connector" ] && [ "$(cat "$connector/enabled")" = enabled ] &&
        [ "$(cat "$connector/dpms")" = On ] || return 1
    printf '%s\n' "$connector"
}

snapshot_state()
{
    for state in /proc/uptime /sys/power/mem_sleep /sys/power/suspend_stats/success \
        /sys/power/suspend_stats/fail "$spi_device"/power/runtime_status \
        "$spi_device"/power/control "$spi_controller"/power/runtime_status \
        /sys/class/drm/card*-DSI-*/enabled /sys/class/drm/card*-DSI-*/dpms \
        /sys/class/backlight/*/bl_power /sys/class/backlight/*/brightness; do
        [ -r "$state" ] || continue
        value=$(cat "$state" 2>/dev/null) || continue
        printf '%s=%s\n' "$state" "$value"
    done
    if [ -S /run/dbus/system_bus_socket ] && command -v dbus-send >/dev/null; then
        for method in get_display_status get_tklock_mode; do
            value=$(bus_reply --dest=com.nokia.mce /com/nokia/mce/request \
                "com.nokia.mce.request.$method" 2>/dev/null | sed -n 's/^[[:space:]]*string "\([^"]*\)".*/\1/p')
            printf 'mce/%s=%s\n' "$method" "${value:-unavailable}"
        done
    fi
    dmesg 2>/dev/null | grep -Ei 'goodix|PM: suspend|PM: resume' | tail -35
}

if [ "$mode" = --halium-settings ]; then
    requested_boot=$2
    halium_display_session || fail halium-display-session
    start_android_pid=$android_pid
    panel=$(live_panel) || fail inactive-dsi-panel
    export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
    pid=$(compositor_pid)
    case "$pid" in ''|*[!0-9]*) fail no-system-compositor-owner-for-run ;; esac
    [ "$(readlink "/proc/$pid/exe")" = /usr/bin/lipstick ] || fail lipstick-not-running
fi
if [ "$mode" = --settings ] || [ "$mode" = --halium-settings ]; then
    export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
    [ "$(compositor_pid)" = "$pid" ] || fail no-system-compositor-owner-for-run
    start_window=$(top_window_pid)
    [ -n "$start_window" ] || fail initial-topmost-window-query
    if "$busybox" pidof jolla-settings >/dev/null; then fail settings-already-running; fi
fi

if [ "$mode" = --hardware ] || [ "$mode" = --halium-settings ]; then
    logs=$(mktemp -d /run/marble-phone-touch.XXXXXX)
else
    logs=$(mktemp -d "$run/touch-bench.XXXXXX")
fi
snapshot_state > "$logs/state-before.log"
boot_id=$(cat /proc/sys/kernel/random/boot_id)
# Open the event queue before announcing that a physical gesture may begin.
exec 3< "$device"
cat /proc/interrupts > "$logs/interrupts-before.log" 2>/dev/null || :
printf 'marble_phone_graphics_touch=armed|device=%s|scope=%s|seconds=%s|logs=%s|boot_id=%s\n' \
    "$device" "$mode" "$seconds" "$logs" "$boot_id"
status=0
"$busybox" timeout "$seconds" "$busybox" dd bs=24 count=16384 <&3 > "$logs/input.bin" 2> "$logs/capture.log" || status=$?
cat /proc/interrupts > "$logs/interrupts-after.log" 2>/dev/null || :
exec 3<&-
snapshot_state > "$logs/state-after.log"
before=$(goodix_interrupts "$logs/interrupts-before.log")
after=$(goodix_interrupts "$logs/interrupts-after.log")
irq=${before%% *}
if [ -n "$irq" ] && [ "$irq" = "${after%% *}" ] && [ "${after#* }" -ge "${before#* }" ]; then
    before=${before#* }
    after=${after#* }
    for attribute in hwirq chip_name type actions wakeup; do
        path=/sys/kernel/irq/$irq/$attribute
        if [ -r "$path" ]; then
            printf '%s=%s\n' "$attribute" "$(cat "$path")"
        fi
    done > "$logs/irq-state.log"
    printf 'marble_phone_graphics_touch_irq|driver=goodix-berlin|irq=%s|before=%s|after=%s|delta=%s\n' \
        "$irq" "$before" "$after" "$((after - before))"
else
    printf '%s\n' 'marble_phone_graphics_touch_irq=unavailable|driver=goodix-berlin'
fi
case "$status" in 0|124|143) ;; *) fail evdev-read-failed ;; esac
if ! decode_events "$logs/input.bin" > "$logs/events.log"; then
    cat "$logs/events.log"
    fail no-complete-goodix-contact
fi
cat "$logs/events.log"
printf 'marble_phone_graphics_touch=observed|scope=device-node|device=%s|capture=passive\n' "$device"
case "$mode" in --settings|--halium-settings) ;; *) exit 0 ;; esac

[ "$(compositor_pid)" = "$pid" ] || fail compositor-changed-during-capture
if [ "$mode" = --halium-settings ]; then
    halium_display_session && [ "$android_pid" = "$start_android_pid" ] &&
        [ "$(live_panel)" = "$panel" ] || fail halium-display-session-changed
fi
for _ in 1 2 3 4 5; do
    foreground=$(top_window_pid)
    case "$foreground" in
        ''|*[!0-9]*|0) ;;
        *) if [ "$foreground" != "$start_window" ] &&
            [ "$(cat "/proc/$foreground/comm" 2>/dev/null)" = jolla-settings ]; then
                printf 'marble_phone_graphics_touch=ready|scope=foreground-window|app=jolla-settings|pid=%s|display_image=unverified\n' "$foreground"
                exit 0
           fi ;;
    esac
    sleep 1
done
fail no-new-foreground-settings-window
