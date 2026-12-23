#!/bin/sh
set -eu

prefix=/marble-native-weston
gpu_prefix=/marble-gpu
bb=/usr/local/libexec/marble-netboot/busybox
work=/marble-net/www
runtime=/run/marble-user
display=marble-wayland
run_as=/usr/local/libexec/run-as-sailfish
weston=
settings=
udev=
lipstick=
touch_device=

cleanup()
{
    for pid in "$lipstick" "$settings" "$weston" "$udev"; do
        if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || :; fi
    done
    if [ -r "$runtime/settings.syscalls" ]; then
        tail -n 200 "$runtime/settings.syscalls" > "$work/display-strace.log"
    fi
}
trap cleanup EXIT
trap 'exit 1' INT TERM

test -d "$runtime"
test -c /dev/dri/card0
mkdir -p /dev/input /dev/shm
chmod 1777 /dev/shm
for event in /sys/class/input/event*/dev; do
    [ -r "$event" ] || continue
    IFS=: read -r major minor < "$event"
    item=${event%/dev}
    node="/dev/input/${item##*/}"
    [ -c "$node" ] || mknod -m 0600 "$node" c "$major" "$minor"
done
if [ ! -S /run/udev/control ]; then
    /usr/lib/systemd/systemd-udevd > "$work/display-udev.log" 2>&1 &
    udev=$!
    for _ in 1 2 3 4 5; do
        if [ -S /run/udev/control ]; then break; fi
        kill -0 "$udev"
        sleep 1
    done
fi
test -S /run/udev/control
udevadm trigger --action=add --subsystem-match=drm
udevadm trigger --action=add --subsystem-match=input
udevadm settle --timeout=8
config=/marble-net/native-weston.ini
cat > "$config" <<'INI'
[output]
name=DSI-1
mode=preferred
[output]
name=Virtual-1
mode=off
INI

use_turnip()
{
    export LD_LIBRARY_PATH="$gpu_prefix/lib"
    export VK_DRIVER_FILES="$gpu_prefix/share/vulkan/icd.d/marble-freedreno.json"
    export VK_ICD_FILENAMES="$VK_DRIVER_FILES"
    export MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink LIBGL_DRIVERS_PATH="$gpu_prefix/lib/dri"
    unset LIBGL_ALWAYS_SOFTWARE
}

try_direct_kms()
(
    direct="$runtime/direct-kms"
    home=/usr/share/lipstick-jolla-home-qt5
    mkdir -m 0755 "$direct" || exit 1
    chown 100000:100000 "$direct" || exit 1
    backup=$(mktemp -d /run/marble-kms-backup.XXXXXXXX) || exit 1
    cp -p "$home/compositor.qml" "$home/lockscreen/LockScreen.qml" "$backup/" || exit 1
    app=
    cleanup_direct()
    {
        if [ -n "$app" ]; then
            kill "$app" 2>/dev/null || :
            wait "$app" 2>/dev/null || :
        fi
        cp -p "$backup/compositor.qml" "$home/compositor.qml"
        cp -p "$backup/LockScreen.qml" "$home/lockscreen/LockScreen.qml"
        rm -f "$backup/compositor.qml" "$backup/LockScreen.qml"
        rmdir "$backup"
        if [ -f "$work/lipstick-client.log" ]; then
            mv "$work/lipstick-client.log" "$work/direct-lipstick-client.log"
        fi
    }
    trap cleanup_direct EXIT
    trap 'exit 1' INT TERM

    for event in /sys/class/input/event*/device/name; do
        [ -r "$event" ] || continue
        IFS= read -r name < "$event"
        [ "$name" = goodix_ts ] || continue
        event_path=${event%/device/name}
        touch="/dev/input/${event_path##*/}"
        break
    done
    [ -n "${touch:-}" ] || exit 1
    chown 0:100000 /dev/dri/card0 "$touch" || exit 1
    chmod 0660 /dev/dri/card0 "$touch" || exit 1

    use_turnip
    export HOME=/home/defaultuser USER=defaultuser LOGNAME=defaultuser
    export XDG_RUNTIME_DIR="$runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/session-bus"
    export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
    export QSG_INFO=1 WAYLAND_DEBUG=1 QT_LOGGING_TO_CONSOLE=1 QT_WAYLAND_DISABLE_WINDOWDECORATION=1
    export QT_QPA_EGLFS_NO_LIBINPUT=1 QT_QPA_EVDEV_TOUCHSCREEN_PARAMETERS="$touch"
    /usr/local/libexec/marble-native-lipstick --direct-kms > "$work/direct-lipstick-session.log" 2>&1 &
    app=$!

    wait_direct()
    {
        for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
            if grep -qE "$1" "$work/lipstick-client.log" 2>/dev/null; then return 0; fi
            kill -0 "$app" 2>/dev/null || return 1
            sleep 1
        done
        return 1
    }
    capture_direct()
    {
        touch "$direct/$1.capture" || return 1
        for _ in 1 2 3 4 5 6; do
            if [ -s "$direct/direct-$1.png" ] &&
                "$gpu_prefix/bin/check-visible-png" "$direct/direct-$1.png"; then
                cp "$direct/direct-$1.png" "$work/$2"
                return $?
            fi
            kill -0 "$app" 2>/dev/null || return 1
            sleep 1
        done
        return 1
    }
    wait_direct 'marble_direct_kms=mode-set\|.*width=1080\|height=2400' || exit 1
    wait_direct 'marble_direct_kms=page-flipped\|.*prime=1' || exit 1
    wait_direct 'GL_RENDERER:.*Adreno' || exit 1
    wait_direct 'marble_native_lipstick_state.*screenLocked=true.*init=true' || exit 1
    capture_direct 1 display-direct-lock.png || exit 1
    /usr/local/libexec/probe-native-touch "$touch" 63 535 825 535 > "$work/direct-input.log" || exit 1
    wait_direct 'marble_native_lipstick_state.*home=true\|screenLocked=false' || exit 1
    capture_direct 2 display-direct-home.png || exit 1
    /usr/local/libexec/probe-native-touch "$touch" 500 997 500 225 >> "$work/direct-input.log" || exit 1
    wait_direct 'marble_native_lipstick_state.*launcherActive=true\|launcherShown=true' || exit 1
    capture_direct 3 display-direct-launcher.png || exit 1
    if "$bb" pidof weston >/dev/null; then exit 1; fi

    printf '%s\n' 'marble_direct_kms=ready|owner=lipstick|backend=eglfs-kms|renderer=turnip|touch=passed' \
        > "$work/direct-kms-status"
    if [ -f /run/marble-native-power-ready ]; then
        dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request \
            com.nokia.mce.request.set_config string:/system/osso/dsm/display/display_never_blank variant:int32:0 \
            > "$work/direct-display-policy.log" 2>&1 || :
    fi
    if [ "${1:-}" = --resident ]; then
        : > /marble-net/resident-ui-ready
        result=0
        wait "$app" || result=$?
        printf 'marble_direct_kms=exited|status=%s\n' "$result"
        exit 1
    fi
)

if [ -r /marble-direct-qt/kms.json ] && [ -x /usr/local/libexec/marble-native-lipstick ] &&
    [ -x "$gpu_prefix/bin/check-visible-png" ] && grep -q '^marble_vulkan=ready|' "$work/gpu.log"; then
    if try_direct_kms "$@"; then
        exit 0
    fi
    if [ -f /marble-net/resident-ui-ready ]; then
        exit 1
    fi
    rm -f "$work/lipstick-readiness" /marble-net/resident-ui-ready
    printf '%s\n' 'marble_direct_kms=fallback|reason=direct-probe-failed' > "$work/direct-kms-status"
fi

start_weston()
{
    (
        export SEATD_VTBOUND=0 LIBSEAT_BACKEND=builtin XDG_RUNTIME_DIR="$runtime"
        export LD_LIBRARY_PATH="$prefix/lib"
        weston_config=$config
        if [ "$renderer" = turnip ]; then
            use_turnip
            export LD_LIBRARY_PATH="$LD_LIBRARY_PATH:$prefix/lib"
            export MARBLE_DRM_LINEAR_SCANOUT=1
            weston_config="$config.gl"
            cat "$config" > "$weston_config"
            printf '\n[shell]\nbackground-color=0xff172a34\n' >> "$weston_config"
        fi
        exec "$prefix/bin/weston" --backend=drm-backend.so --shell=kiosk-shell.so \
            --drm-device=card0 --socket="$display" --idle-time=0 --debug --config="$weston_config" \
            --continue-without-input --log="$weston_log" "$@"
    ) &
    weston=$!
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        if [ -S "$runtime/$display" ] && grep -Eq "Output 'DSI[^']*' enabled" "$weston_log"; then
            if [ "$renderer" = pixman ]; then return 0; fi
            grep -Eiq 'GL renderer:.*(Adreno|FD725)' "$weston_log" || return 1
            sleep 2
            if grep -Eq 'failed to create kms fb|failed to get drm_fb for bo' "$weston_log"; then
                return 1
            fi
            kill -0 "$weston" 2>/dev/null
            return $?
        fi
        kill -0 "$weston" 2>/dev/null || return 1
        sleep 1
    done
    return 1
}

renderer=pixman
if [ "${MARBLE_DISABLE_GL:-0}" != 1 ] &&
    [ -r "$prefix/lib/libweston-10/gl-renderer.so" ] &&
    [ -r "$work/gpu.log" ] && grep -q '^marble_vulkan=ready|' "$work/gpu.log"; then
    renderer=turnip
    weston_log="$work/display-weston-gl.log"
    if ! start_weston; then
        kill "$weston" 2>/dev/null || :
        wait "$weston" 2>/dev/null || :
        rm -f "$runtime/$display" "$runtime/$display.lock"
        renderer=pixman
    fi
fi
if [ "$renderer" = pixman ]; then
    weston_log="$work/display-weston.log"
    start_weston --use-pixman
else
    cp "$weston_log" "$work/display-weston.log"
fi
printf 'marble_native_compositor=ready|renderer=%s|output=DSI-1\n' "$renderer" > "$work/display-renderer"
chown 100000:100000 "$runtime/$display"
chmod 0660 "$runtime/$display"

export HOME=/home/defaultuser USER=defaultuser LOGNAME=defaultuser
export XDG_RUNTIME_DIR="$runtime" WAYLAND_DISPLAY="$display"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/session-bus"
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
cutout_height=$("$run_as" dconf read /desktop/sailfish/silica/cutouts |
    sed -n 's/^\[\[[0-9][0-9]*, 0, [0-9][0-9]*, \([0-9][0-9]*\)\]\]$/\1/p')
cutout_offset=$((${cutout_height:-0} * 1000 / 2400))
if [ "$renderer" = turnip ]; then
    export QSG_INFO=1
fi
qt_mode=${MARBLE_ACCELERATE_QT:-auto}
if [ "$qt_mode" = auto ] &&
    [ -r "$gpu_prefix/share/marble/mesa-wayland-kopper-no-render-node.patch" ]; then
    qt_mode=1
fi
qt_renderer=software
if [ "$renderer" = turnip ] && [ "$qt_mode" = 1 ]; then
    qt_renderer=turnip
    use_turnip
elif [ -d /marble-gfx/lib ]; then
    unset MESA_LOADER_DRIVER_OVERRIDE VK_DRIVER_FILES VK_ICD_FILENAMES
    export LD_LIBRARY_PATH=/marble-gfx/lib
    export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=softpipe LIBGL_DRIVERS_PATH=/marble-gfx/dri
    export __EGL_VENDOR_LIBRARY_FILENAMES=/marble-gfx/egl_vendor.d/50_mesa.json
fi
export QT_QPA_PLATFORM=wayland
export QT_WAYLAND_DISABLE_WINDOWDECORATION=1 QT_LOGGING_TO_CONSOLE=1 WAYLAND_DEBUG=1
tracer=/usr/local/libexec/marble-display-strace
lipstick_helper=/usr/local/libexec/marble-native-lipstick
if [ -x "$tracer" ] && [ ! -x "$lipstick_helper" ]; then
    "$run_as" "$tracer" -f -qq -s 160 -o "$runtime/settings.syscalls" /usr/bin/jolla-settings \
        > "$work/display-settings.log" 2>&1 &
else
    "$run_as" /usr/bin/jolla-settings > "$work/display-settings.log" 2>&1 &
fi
settings=$!

retry_display()
{
    reason=$1
    shift
    printf 'marble_native_compositor=fallback|reason=%s|renderer=%s|qt=%s\n' \
        "$reason" "$renderer" "$qt_renderer" > "$work/display-gl-fallback"
    kill -KILL "$settings" 2>/dev/null || :
    wait "$settings" 2>/dev/null || :
    kill "$weston" 2>/dev/null || :
    wait "$weston" 2>/dev/null || :
    rm -f "$runtime/$display" "$runtime/$display.lock"
    unset MESA_LOADER_DRIVER_OVERRIDE VK_DRIVER_FILES VK_ICD_FILENAMES QSG_INFO
    if [ "$qt_renderer" = turnip ]; then
        export MARBLE_ACCELERATE_QT=0
    else
        export MARBLE_DISABLE_GL=1
    fi
    exec /bin/sh "$0" "$@"
}

buffer_trace='wl_surface[@#][0-9]+\.attach\(wl_buffer[@#]'
for _ in 1 2 3 4 5 6; do
    if grep -qE "$buffer_trace" "$work/display-settings.log"; then break; fi
    kill -0 "$settings" "$weston" 2>/dev/null || break
    sleep 1
done
if ! grep -qE "$buffer_trace" "$work/display-settings.log" && [ "$qt_renderer" = turnip ]; then
    retry_display qt-no-buffer "$@"
fi
grep -qE "$buffer_trace" "$work/display-settings.log"
grep -Eq "Output 'DSI[^']*' enabled" "$work/display-weston.log"
capture_output()
{
    output=$1
    capture=$(mktemp -d "$work/capture.XXXXXXXX")
    (
        cd "$capture"
        LD_LIBRARY_PATH="$prefix/lib" "$prefix/bin/weston-screenshooter"
        for png in wayland-screenshot-*.png; do
            if [ -s "$png" ]; then mv "$png" "$output"; break; fi
        done
    )
    rmdir "$capture"
    test -s "$output"
}
if [ -x "$prefix/bin/weston-screenshooter" ]; then
    capture_output "$work/display-settings.png"
fi
if [ "$renderer" = turnip ] && [ -x "$gpu_prefix/bin/check-visible-png" ] &&
    ! "$gpu_prefix/bin/check-visible-png" "$work/display-settings.png"; then
    sleep 3
    if ! capture_output "$work/display-settings.png" ||
        ! "$gpu_prefix/bin/check-visible-png" "$work/display-settings.png"; then
        retry_display black-turnip-output "$@"
    fi
fi
if [ "$qt_renderer" = turnip ] &&
    ! grep -qiE 'GL_RENDERER:.*Adreno' "$work/display-settings.log"; then
    retry_display qt-renderer-unverified "$@"
fi
printf 'marble_native_qt=ready|renderer=%s\n' "$qt_renderer" > "$work/display-qt-renderer"
printf '%s\n' 'marble_native_display=ready|mode=wayland-drm-kms|app=jolla-settings' > "$work/display-status"
if [ -x /usr/local/libexec/probe-native-touch ]; then
    display_y=97
    if [ "$cutout_offset" -gt 0 ]; then display_y=$((87 + cutout_offset)); fi
    for event in /sys/class/input/event*/device/name; do
        [ -r "$event" ] || continue
        IFS= read -r name < "$event"
        [ "$name" = goodix_ts ] || continue
        path=${event%/device/name}
        touch_device="/dev/input/${path##*/}"
        if /usr/local/libexec/probe-native-touch "$touch_device" 145 "$display_y" > "$work/touch-status" 2>&1; then
            sleep 3
            if grep -Eq 'wl_touch[@#][0-9]+\.down\(' "$work/display-settings.log" &&
                capture_output "$work/display-after-touch.png" &&
                ! cmp -s "$work/display-settings.png" "$work/display-after-touch.png"; then
                printf '%s\n' 'marble_native_touch=ready|mode=evdev-injection|wayland_touch_down=yes|frame_changed=yes' >> "$work/touch-status"
            fi
        fi
        break
    done
fi
if [ -x "$lipstick_helper" ]; then
    kill -KILL "$settings" 2>/dev/null || :
    wait "$settings" 2>/dev/null || :
    settings=
    "$lipstick_helper" "$runtime/$display" \
        > "$work/lipstick-session.log" 2>&1 &
    lipstick=$!
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        if [ -s "$work/lipstick-readiness" ] &&
            grep -qE "$buffer_trace" "$work/lipstick-client.log"; then
            sleep 9
            if capture_output "$work/display-lipstick.png" &&
                ! cmp -s "$work/display-settings.png" "$work/display-lipstick.png"; then
                printf '%s\n' 'marble_native_lipstick=captured|mode=wayland-drm-kms|buffer=submitted' \
                    > "$work/lipstick-status"
            fi
            if [ -n "$touch_device" ]; then
                /usr/local/libexec/probe-native-touch "$touch_device" 63 535 825 535 \
                    > "$work/lipstick-input.log" 2>&1 || :
                sleep 6
                capture_output "$work/display-lipstick-pager.png" || :
                /usr/local/libexec/probe-native-touch "$touch_device" 500 997 500 225 \
                    >> "$work/lipstick-input.log" 2>&1 || :
                for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do
                    if grep -q 'marble_native_lipstick_state.*launcherActive=true|launcherShown=true' \
                        "$work/lipstick-client.log"; then
                        sleep 4
                        capture_output "$work/display-lipstick-launcher.png" || break
                        if ! "$bb" pidof jolla-settings >/dev/null; then
                            # Silica shifts the first row below the panel's top cutout.
                            settings_y=$((31 + cutout_offset))
                            /usr/local/libexec/probe-native-touch "$touch_device" 73 "$settings_y" \
                                >> "$work/lipstick-input.log" 2>&1 || break
                            for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
                                settings_pid=$("$bb" pidof jolla-settings) && break
                                sleep 1
                            done
                            if [ -n "$settings_pid" ]; then
                                sleep 9
                                capture_output "$work/display-lipstick-app.png" &&
                                    printf '%s\n' "marble_native_lipstick_app=captured|app=jolla-settings|pid=$settings_pid" \
                                        > "$work/lipstick-app-status"
                            fi
                        fi
                        break
                    fi
                    kill -0 "$lipstick" 2>/dev/null || break
                    sleep 1
                done
            fi
            break
        fi
        kill -0 "$lipstick" 2>/dev/null || break
        sleep 1
    done
fi
if [ "${1:-}" = --resident ]; then
    test -s "$work/display-lipstick.png"
    test -s "$work/display-lipstick-pager.png"
    : > /marble-net/resident-ui-ready
    while kill -0 "$weston" "$lipstick" 2>/dev/null; do sleep 2; done
    exit 1
fi
sleep 5
