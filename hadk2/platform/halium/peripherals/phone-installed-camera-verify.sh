#!/bin/sh
# Verify the installed camera through Sailfish's normal launcher.
set -eu
export LC_ALL=C

[ "$#" = 1 ] || { [ "$#" = 3 ] && [ "$2" = --drawer ] && [ -x "$3" ]; }
boot=$1
entry=desktop-dbus
if [ "$#" = 3 ]; then entry=drawer-touch; fi
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(cat /marble-net/mainline-identity)" = '7b02612010000053 physical marble' ]
[ -s /marble-net/sidecar-root ] && [ ! -e /marble-net/sidecar-storage ]
systemctl is-active --quiet marble-halium-camera.service
rpm -V adaptation-marble-halium-camera
[ -z "$(pidof jolla-camera || :)" ]
as_owner()
{
    runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"
}
topmost()
{
    dbus-send --system --print-reply --reply-timeout=900 --dest=org.nemomobile.compositor / \
        org.nemomobile.compositor.privateTopmostWindowProcessId |
        awk '$1 == "int32" && $2 > 0 { print $2 }'
}
camera=
cleanup()
{
    result=$?
    trap - EXIT HUP INT TERM
    if [ -n "$camera" ] && [ "$(pidof jolla-camera || :)" = "$camera" ]; then
        kill -TERM "$camera" || result=1
        for _ in 1 2 3 4; do
            [ -e "/proc/$camera" ] || break
            sleep 1
        done
        [ -z "$(pidof jolla-camera || :)" ] || result=1
    fi
    systemctl is-active --quiet marble-halium-camera.service || result=1
    printf 'marble_halium_camera_app_cleanup|result=%s\n' "$result"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
display_status()
{
    dbus-send --system --print-reply --reply-timeout=1200 --dest=com.nokia.mce /com/nokia/mce/request \
        com.nokia.mce.request.get_display_status | awk -F '"' '/string/ { print $2 }'
}
dbus-send --system --print-reply --reply-timeout=1800 --dest=com.nokia.mce /com/nokia/mce/request \
    com.nokia.mce.request.req_display_state_on >/dev/null
for _ in 1 2 3 4 5; do
    [ "$(display_status)" != on ] || break
    sleep 1
done
[ "$(display_status)" = on ]
[ "$(busctl --timeout=3 get-property org.nemomobile.devicelock /devicelock \
    org.nemomobile.devicelock.DeviceLock Enabled)" = 'b false' ]
dbus-send --system --print-reply --reply-timeout=1800 --dest=com.nokia.mce /com/nokia/mce/request \
    com.nokia.mce.request.req_tklock_mode_change string:unlocked >/dev/null
if [ "$entry" = drawer-touch ]; then
    settings=$(pidof jolla-settings)
    [ "$(topmost)" = "$settings" ]
    "$3" /dev/input/event2 980 530 590 530
    sleep 0.8
    [ "$(topmost)" != "$settings" ]
    "$3" /dev/input/event2 500 997 500 420
    sleep 1.1
    "$3" /dev/input/event2 441 36
else
    as_owner dbus-send --session --print-reply --reply-timeout=2700 --dest=com.jolla.camera / \
        com.jolla.camera.ui.showViewfinder variant:string:image || :
fi
for _ in $(seq 1 12); do
    pid=$(pidof jolla-camera || :)
    case "$pid" in ''|*[!0-9]*) sleep 1; continue ;; esac
    camera=$pid
    top=$(topmost)
    if [ "$camera" = "$top" ] &&
        grep -Eq '^Seccomp:[[:space:]]+2$' "/proc/$camera/status" &&
        grep -Eq '^NoNewPrivs:[[:space:]]+1$' "/proc/$camera/status" &&
        grep -Fq ' /usr/lib64/gstreamer-1.0/libgstdroid.so' "/proc/$camera/maps" &&
        journalctl --boot --no-pager -o cat "_PID=$camera" |
            grep -E '^CAMERA_STARTUP gst-droid-dev [0-9]+ ms first raw preview callback size=[1-9][0-9]* use_raw_data=1$'; then
        printf 'marble_halium_camera_app=ready|boot_id=%s|pid=%s|entry=%s|frames=physical|sandbox=seccomp\n' \
            "$boot" "$camera" "$entry"
        exit
    fi
    sleep 1
done
if [ -n "$camera" ] && [ -r "/proc/$camera/environ" ]; then
    tr '\000' '\n' < "/proc/$camera/environ" | grep '^QT_GSTREAMER_CAMERABIN_' || :
    journalctl --boot --no-pager -o cat "_PID=$camera" -n 20 || :
fi
printf 'marble_halium_camera_app=blocked|boot_id=%s|pid=%s|foreground=%s\n' \
    "$boot" "${camera:-none}" "${top:-none}"
exit 1
