#!/bin/sh
set -eu

port=$1
token=$2
mode=${3:-settings}
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export HOME=/home/defaultuser USER=defaultuser LOGNAME=defaultuser
export XDG_RUNTIME_DIR=/run/marble-user
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/marble-user/session-bus
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
export WAYLAND_DISPLAY=wayland-marble-live
run_as=/usr/local/libexec/run-as-sailfish
output="$XDG_RUNTIME_DIR/interactive-preview"
case "$mode" in
    settings) ;;
    lipstick) output="$XDG_RUNTIME_DIR/lipstick-preview" ;;
    *) exit 2 ;;
esac
mkdir -p "$output"
chown 100000:100000 "$output"
chmod 0700 "$output"

compositor=
app=
web=
services=
required_services=
cleanup() {
    for pid in "$web" "$app" "$compositor" $services; do
        if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || :; fi
    done
}
trap cleanup EXIT
trap 'exit 0' TERM INT

wait_name() {
    for _ in 1 2 3 4 5; do
        if "$run_as" /usr/bin/dbus-send "--$1" --print-reply --dest=org.freedesktop.DBus / \
            org.freedesktop.DBus.NameHasOwner "string:$2" | grep -q 'boolean true'; then
            return 0
        fi
        sleep 1
    done
    return 1
}

if [ "$mode" = lipstick ]; then
    export HOME="$output/home" XDG_RUNTIME_DIR="$output/xdg" MARBLE_PREVIEW_TOUCH=1
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$output/session-bus"
    export DBUS_SYSTEM_BUS_ADDRESS="unix:path=$output/system-bus"
    "$run_as" mkdir -p "$HOME/.config" "$XDG_RUNTIME_DIR"
    "$run_as" touch "$HOME/.config/jolla-startupwizard-usersession-done"
    mkdir -p /var/lib/mce /run/mce /dev/input /run/nemo-devicelock
    chown 100000:100000 /run/nemo-devicelock
    rm -f "$output/session-bus" "$output/system-bus"
    cat > "$output/system.conf" <<EOF
<busconfig>
  <type>system</type>
  <listen>$DBUS_SYSTEM_BUS_ADDRESS</listen>
  <policy context="default">
    <allow user="root"/>
    <allow user="defaultuser"/>
    <allow send_destination="*"/>
    <allow receive_sender="*"/>
    <allow own="*"/>
  </policy>
</busconfig>
EOF
    /usr/bin/dbus-daemon --config-file="$output/system.conf" --nofork > "$output/system.log" 2>&1 &
    services="$! $services"
    required_services="$! $required_services"
    "$run_as" /usr/bin/dbus-daemon --session --address="$DBUS_SESSION_BUS_ADDRESS" --nofork > "$output/session.log" 2>&1 &
    services="$! $services"
    required_services="$! $required_services"
    for _ in 1 2 3 4 5; do
        if [ -S "$output/session-bus" ] && [ -S "$output/system-bus" ]; then break; fi
        sleep 1
    done
    test -S "$output/session-bus"
    test -S "$output/system-bus"
    "$run_as" /usr/libexec/dconf-service > "$output/dconf.log" 2>&1 &
    services="$! $services"
    required_services="$! $required_services"
    wait_name session ca.desrt.dconf
    "$run_as" /usr/bin/dconf write /desktop/lipstick-jolla-home/pinned_launcher_hint_count 2
    QT_QPA_PLATFORM=offscreen "$run_as" /usr/bin/ambienced > "$output/ambienced.log" 2>&1 &
    services="$! $services"
    /usr/sbin/mce --force-stderr > "$output/mce.log" 2>&1 &
    services="$! $services"
    required_services="$! $required_services"
    "$run_as" /usr/lib64/qt5/plugins/devicelock/encsfa --daemon > "$output/lock.log" 2>&1 &
    services="$! $services"
    required_services="$! $required_services"
    wait_name system com.nokia.mce
    wait_name system org.nemomobile.devicelock
    /usr/bin/dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request \
        com.nokia.mce.request.set_config string:/system/osso/dsm/display/display_never_blank variant:int32:1 |
        grep -q 'boolean true'
    /usr/bin/dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request \
        com.nokia.mce.request.req_display_state_on > /dev/null
fi

LD_LIBRARY_PATH=/marble-weston/lib:/marble-gfx/lib \
    "$run_as" /marble-weston/bin/weston --debug --no-config --backend=headless-backend.so \
    --use-pixman --shell=kiosk-shell.so --modules=preview-seat.so --idle-time=0 \
    --socket="$WAYLAND_DISPLAY" --width=540 --height=1080 --log="$output/weston.log" &
compositor=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
    if [ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ] && [ -S "$XDG_RUNTIME_DIR/marble-preview-input.sock" ]; then
        break
    fi
    sleep 1
done
test -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"
test -S "$XDG_RUNTIME_DIR/marble-preview-input.sock"

export QT_QPA_PLATFORM=wayland QT_WAYLAND_DISABLE_WINDOWDECORATION=1
export LIBGL_ALWAYS_SOFTWARE=1 LIBGL_DRIVERS_PATH=/marble-gfx/dri GALLIUM_DRIVER=softpipe
export __EGL_VENDOR_LIBRARY_FILENAMES=/marble-gfx/egl_vendor.d/50_mesa.json
if [ "$mode" = lipstick ]; then
    parent_socket="$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"
    WAYLAND_DISPLAY=wayland-sailfish-lipstick LD_LIBRARY_PATH=/marble-gfx/lib \
        QT_WAYLAND_CLIENT_BUFFER_INTEGRATION=shm QT_QUICK_BACKEND=software \
        "$run_as" /usr/bin/dbus-update-activation-environment WAYLAND_DISPLAY \
        LD_LIBRARY_PATH QT_QPA_PLATFORM QT_WAYLAND_DISABLE_WINDOWDECORATION \
        QT_WAYLAND_CLIENT_BUFFER_INTEGRATION QT_QUICK_BACKEND LIBGL_ALWAYS_SOFTWARE \
        LIBGL_DRIVERS_PATH GALLIUM_DRIVER __EGL_VENDOR_LIBRARY_FILENAMES
    WAYLAND_DISPLAY=wayland-sailfish-lipstick LD_LIBRARY_PATH=/marble-gfx/lib \
        "$run_as" /marble-gfx/bin/wayland-parent "$parent_socket" \
        /usr/bin/lipstick > "$output/lipstick.log" 2>&1 &
else
    LD_LIBRARY_PATH=/marble-gfx/lib "$run_as" /usr/bin/jolla-settings > "$output/settings.log" 2>&1 &
fi
app=$!
"$run_as" /usr/bin/python3 /usr/local/libexec/marble-serve-preview.py "$port" "$token" "$mode" &
web=$!
if [ "$mode" = lipstick ]; then
    wait_name system org.nemomobile.compositor
else
    sleep 1
fi
kill -0 "$compositor"
kill -0 "$app"
kill -0 "$web"
printf 'marble_interactive_preview=ready|mode=%s|weston_pid=%s|app_pid=%s|web_pid=%s|port=%s\n' \
    "$mode" "$compositor" "$app" "$web" "$port"
while kill -0 "$app" "$compositor" "$web" $required_services 2>/dev/null; do sleep 3; done
exit 1
