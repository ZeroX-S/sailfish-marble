#!/bin/sh
# Prove real Binder endpoints, buffer access and the HWC2 mode without presenting a frame.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin

stage=/run/marble-halium
tools=/usr/libexec/marble-halium-graphics
busybox=/marble-net/.watchdog/busybox
allocator=vendor.qti.hardware.display.allocator
composer=vendor.qti.hardware.display.composer
allocator_interface=android.hardware.graphics.allocator@4.0::IAllocator/default
composer_interface=android.hardware.graphics.composer@2.4::IComposer/default

fail()
{
    printf 'marble_halium_hwc_probe=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ -f /run/marble-halium-enable ] && [ -f /run/marble-halium-dedicated-kernel ] &&
    [ -f "$stage/graphics-device-entries" ] || fail dedicated-graphics-profile-required
[ -S "$stage/socket/property_service" ] || fail property-service-unavailable

bounded()
{
    if command -v timeout >/dev/null 2>&1; then
        timeout -k 2 "$@"
    else
        [ -x "$busybox" ] || fail missing-timeout-tool
        "$busybox" timeout -k 2 "$@"
    fi
}

android()
{
    bounded 6 lxc-attach -n android --clear-env -- "$@"
}

ensure_running()
{
    service=$1
    attempt=0
    while [ "$attempt" -lt 5 ]; do
        state=$(android /system/bin/getprop "init.svc.$service" || :)
        [ "$state" != running ] || return 0
        if [ "$attempt" -eq 0 ]; then
            android /system/bin/setprop ctl.start "$service" || fail "start-$service"
        fi
        attempt=$((attempt + 1))
        sleep 1
    done
    fail "service-not-running-$service"
}

service_pid()
{
    interface=$1
    executable=$2
    attempt=0
    while [ "$attempt" -lt 4 ]; do
        table=$(android /system/bin/lshal list -i -p || :)
        pid=$(printf '%s\n' "$table" | awk -v interface="$interface" '
            $1 == interface && $2 ~ /^[0-9]+$/ && $2 > 1 { print $2; exit }
        ')
        if [ -n "$pid" ] &&
            [ "$(android /system/bin/toybox readlink "/proc/$pid/exe" || :)" = "$executable" ]; then
            printf '%s\n' "$pid"
            return 0
        fi
        attempt=$((attempt + 1))
        sleep 1
    done
    fail "hwbinder-endpoint-$interface"
}

touch_probe()
{
    for event in /sys/class/input/event*; do
        [ -r "$event/device/name" ] && [ "$(cat "$event/device/name")" = goodix_ts ] || continue
        node=/dev/input/${event##*/}
        [ -c "$node" ] || return 1
        alias=/dev/input/marble-touch
        if [ ! -e "$alias" ] && [ ! -L "$alias" ]; then
            ln -s "${event##*/}" "$alias"
        fi
        [ "$(readlink -f "$alias")" = "$node" ] || return 1
        "$tools/input-probe"
        return
    done
    return 1
}

android /system/bin/sh -c 'test -s /linkerconfig/ld.config.txt &&
    test -r /apex/com.android.vndk.v32/lib64/libdmabufheap.so' || fail android-vndk32-linkerconfig
ensure_running hwservicemanager
ensure_running vndservicemanager

ensure_running "$allocator"
allocator_pid=$(service_pid "$allocator_interface" "/vendor/bin/hw/$allocator-service")
printf 'marble_halium_graphics_binder=ready|interface=%s|pid=%s\n' "$allocator_interface" "$allocator_pid"
bounded 12 "$tools/hwc2-probe" gralloc || fail gralloc-buffer-roundtrip

ensure_running "$composer"
composer_pid=$(service_pid "$composer_interface" "/vendor/bin/hw/$composer-service")
printf 'marble_halium_graphics_binder=ready|interface=%s|pid=%s\n' "$composer_interface" "$composer_pid"
bounded 12 "$tools/hwc2-probe" hwc2 || fail hwc2-physical-mode
EGL_PLATFORM=null bounded 12 "$tools/egl-probe" || fail adreno-egl-readback
[ "$(service_pid "$composer_interface" "/vendor/bin/hw/$composer-service")" = "$composer_pid" ] ||
    fail composer-restarted-during-probe
[ "$(service_pid "$allocator_interface" "/vendor/bin/hw/$allocator-service")" = "$allocator_pid" ] ||
    fail allocator-restarted-during-probe

touch_probe || fail goodix-host-input
printf '%s\n' 'marble_halium_hwc_probe=ready|scope=binder-gralloc-hwc2-mode-adreno-egl-goodix'
