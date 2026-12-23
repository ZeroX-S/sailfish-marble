#!/bin/sh
# Run the release's GStreamer camera plugin as the Sailfish session owner.
set -eu
umask 077

[ "$#" = 2 ] && [ "$(id -u defaultuser)" = 100000 ]
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ]
scope=$(mktemp -d /run/marble-sailfish-gst-camera.XXXXXXXX)
unit=
cleanup()
{
    if [ -n "$unit" ] && systemctl is-active --quiet "$unit"; then
        systemctl stop "$unit"
    fi
    rm -r -- "$scope"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
chmod 0755 "$scope"
install -d -m 0755 "$scope/bin" "$scope/lib" "$scope/plugins"
install -d -o 100000 -m 0700 "$scope/cache"
install -m 0755 "$1/bin/gst-inspect-1.0" "$1/bin/gst-launch-1.0" "$scope/bin/"
install -m 0755 "$1/lib/libgstdroid-1.0.so.0" "$scope/lib/"
factory_library=
case "$2" in
    --full)
        plugin=libgstdroid.so
        install -m 0755 "$1/plugins/$plugin" "$scope/plugins/"
        ;;
    --camera)
        plugin=libgstmarbledroidcamera.so
        factory_library=$scope/lib/libgstdroid.so
        install -m 0755 "$1/lib/$plugin" "$scope/plugins/"
        install -m 0755 "$1/plugins/libgstdroid.so" "$factory_library"
        ;;
    *) exit 2 ;;
esac
for core in app camerabin coreelements videoconvertscale; do
    core_path=/usr/lib64/gstreamer-1.0/libgst$core.so
    [ -f "$core_path" ]
    ln -s "$core_path" "$scope/plugins/"
done
if [ -x "$1/bin/strace" ]; then install -m 0755 "$1/bin/strace" "$scope/strace"; fi

owner_gst()
{
    unit=marble-gst-camera-${scope##*.}-$1.service
    shift
    systemd-run --quiet --wait --pipe --collect --unit="$unit" --uid=defaultuser \
        --property=RuntimeMaxSec=14s --property=TimeoutStopSec=2s --property=LimitCORE=0 \
        /usr/bin/env LD_LIBRARY_PATH="$scope/lib" GST_REGISTRY_FORK=no \
        GST_PLUGIN_PATH_1_0="$scope/plugins" GST_PLUGIN_SYSTEM_PATH_1_0= \
        GST_REGISTRY="$scope/cache/registry" GST_DEBUG_NO_COLOR=1 \
        GST_DEBUG='GST_PLUGIN_LOADING:4,droid*:4' CAMERA_STARTUP_LOG=1 \
        MARBLE_GST_DROID_CAMERA_LIBRARY="$factory_library" \
        XDG_RUNTIME_DIR=/run/user/100000 WAYLAND_DISPLAY=/run/display/wayland-0 \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"
}

set -- "$scope/bin/gst-inspect-1.0" droidcamsrc
if [ -x "$scope/strace" ]; then
    set -- "$scope/strace" -o "$scope/cache/inspect-strace" -f -e trace=openat,ioctl,futex,connect,clone "$@"
fi
owner_gst inspect "$@" > "$scope/inspect.log" 2>&1 || {
    tail -45 "$scope/inspect.log"
    if [ -s "$scope/cache/inspect-strace" ]; then tail -40 "$scope/cache/inspect-strace"; fi
    exit 1
}
grep -F "$plugin" "$scope/inspect.log"
owner_gst preview "$scope/bin/gst-launch-1.0" --no-position -v droidcamsrc name=camera \
    camera.vfsrc '!' 'video/x-raw,format=NV21,width=1280,height=960' '!' \
    queue '!' identity silent=false '!' fakesink sync=false num-buffers=5 > "$scope/preview.log" 2>&1 || {
    tail -65 "$scope/preview.log"
    exit 1
}
grep -F 'Got EOS' "$scope/preview.log"
frames=$(awk '/GstIdentity:.*last-message = chain / { count++ } END { print count + 0 }' "$scope/preview.log")
[ "$frames" -ge 5 ]
printf 'marble_sailfish_gst_camera=ready|caller_uid=100000|size=1280x960|frames=%s\n' "$frames"
