#!/bin/sh
# Start an isolated, time-limited Lipstick/KMS trial in the Marble RAM root.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_phone_graphics=blocked|reason=%s\n' "$1" >&2
    exit 1
}

mode=${1:---check}
archive=${2:-}
seconds=${3:-30}
evdev_file=${4:-}
client_renderer=${MARBLE_PHONE_GRAPHICS_CLIENT_RENDERER:-zink}
no_sim_mode=${MARBLE_PHONE_GRAPHICS_NO_SIM:-0}
case "$mode:$#" in
    --check:0|--check:1|--check:2|--run:2|--run:3|--run:4) ;;
    *) printf 'Usage: %s --check [RENDERER.tar.gz] | --run RENDERER.tar.gz [SECONDS [EVDEV.ko]]\n' "$0" >&2; exit 2 ;;
esac
case "$seconds" in [1-9][0-9]) ;; *) fail invalid-duration ;; esac
[ "$seconds" -le 90 ] || fail invalid-duration
case "$client_renderer" in zink|softpipe) ;; *) fail unsupported-wayland-client-renderer ;; esac
case "$no_sim_mode" in 0|1) ;; *) fail invalid-no-sim-mode ;; esac

[ "$(id -u)" = 0 ] || fail root-required
[ "$(uname -r)" = 7.2.8 ] || fail unexpected-kernel
grep -Fxq ID=sailfishos /etc/sailfish-release || fail unexpected-sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release || fail unexpected-sailfish-release
[ -r /marble-net/mainline-identity ] && [ -f /run/marble-halium-dedicated-kernel ] || fail expected-ram-session
read -r run_id profile board < /marble-net/mainline-identity
[ "$profile:$board" = physical:marble ] || fail unexpected-board
tr '\000' '\n' < /sys/firmware/devicetree/base/compatible | grep -Fxq xiaomi,marble || fail unexpected-board
[ "$(findmnt -nr -o FSTYPE --target /)" = tmpfs ] &&
    [ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ] || fail expected-tmpfs-root-and-run

connector=
for candidate in /sys/class/drm/card*-DSI-*; do
    [ -r "$candidate/status" ] || continue
    grep -Fxq connected "$candidate/status" || continue
    grep -Eq '^1080x2400($|[x@])' "$candidate/modes" || continue
    [ -z "$connector" ] || fail multiple-connected-dsi-connectors
    connector=$candidate
done
[ -n "$connector" ] || fail no-connected-1080x2400-dsi
connector_name=${connector##*/}
card=${connector_name%%-*}
card_name=/dev/dri/$card
[ -c "$card_name" ] || fail missing-kms-device-node
qt_connector=$(printf '%s\n' "${connector_name#*-}" | sed 's/-//g')
render_node=
for node in "/sys/class/drm/$card/device/drm/"renderD*; do
    [ -r "$node/dev" ] && [ -c "/dev/dri/${node##*/}" ] || continue
    [ -z "$render_node" ] || fail multiple-render-nodes-for-dsi-card
    render_node=/dev/dri/${node##*/}
done

renderer_sha=090a6f6b9bea4dd84bf3cd7b4cd1ede485fd5fee69cf47ca2a91136934426aaf
if [ -n "$archive" ]; then
    [ -r "$archive" ] && [ -f "$archive" ] || fail missing-renderer-archive
    actual=$(sha256sum < "$archive")
    [ "${actual%% *}" = "$renderer_sha" ] || fail private-renderer-hash
fi

find_touch()
{
    touch_device=
    for entry in /sys/class/input/event*; do
        [ -r "$entry/device/name" ] && [ -c "/dev/input/${entry##*/}" ] || continue
        grep -Fxq 'Goodix Berlin Capacitive TouchScreen' "$entry/device/name" || continue
        [ -z "$touch_device" ] || fail multiple-goodix-event-nodes
        touch_device=/dev/input/${entry##*/}
    done
}

find_touch
printf 'marble_phone_graphics_inventory|id=%s|card=%s|connector=%s|render=%s|touch=%s\n' \
    "$run_id" "$card_name" "$connector_name" "${render_node:-missing}" "${touch_device:-missing}"
[ "$mode" = --run ] || exit 0
[ -n "$archive" ] && [ -n "$render_node" ] || fail require-renderer-archive-and-msm-render-node
[ -x /usr/bin/lipstick ] && [ -x /usr/bin/dbus-run-session ] || fail required-sailfish-programs-missing

# Serialize trials and leave any active graphical session and its DRM lease alone.
exec 9>/run/marble-phone-graphics.lock
flock -n 9 || fail another-graphics-trial-running
if pgrep -x lipstick >/dev/null || fuser "$card_name" >/dev/null 2>&1; then
    fail display-already-in-use
fi
[ -S /run/dbus/system_bus_socket ] || fail system-dbus-unavailable
owner=$(dbus-send --system --print-reply --reply-timeout=2000 --dest=org.freedesktop.DBus \
    / org.freedesktop.DBus.NameHasOwner string:org.nemomobile.compositor) || fail system-dbus-query
printf '%s\n' "$owner" | grep -Fq 'boolean false' || fail system-compositor-name-in-use

work=$(mktemp -d /run/marble-phone-graphics.XXXXXX)
unit=marble-phone-graphics-${work##*.}.service
device_access=$work/device-access
temporary_user=0
unit_requested=0
restore_device_access()
{
    if [ -f "$device_access" ]; then
        while read -r node group mode; do
            if ! chgrp "$group" "$node" || ! chmod "$mode" "$node"; then
                printf 'marble_phone_graphics_cleanup=blocked|reason=device-access|node=%s\n' "$node" >&2
                status=1
            fi
        done < "$device_access"
    fi
}

cleanup()
{
    status=$?
    trap - EXIT
    if [ "$unit_requested" = 1 ]; then
        systemctl stop "$unit" >/dev/null 2>&1 || :
        systemctl show -p Id -p ActiveState -p Result -p ExecMainStatus "$unit" > "$work/unit.log" 2>&1 || :
        if systemctl is-active --quiet "$unit"; then
            restore_device_access
            printf 'marble_phone_graphics_cleanup=blocked|unit=%s|logs=%s\n' "$unit" "$work" >&2
            exit 1
        fi
        systemctl reset-failed "$unit" >/dev/null 2>&1 || :
    fi
    restore_device_access
    if [ "$temporary_user" = 1 ] && ! userdel defaultuser; then
        printf 'marble_phone_graphics_cleanup=blocked|reason=temporary-user-removal|logs=%s\n' "$work" >&2
        status=1
    fi
    dmesg | tail -n 180 > "$work/kernel-after.log" 2>/dev/null || :
    rm -rf -- "$work/payload" "$work/session" "$work/boot-status" "$work/dconf-db" "$work/launch" "$work/evdev.conf" "$work/LockScreen.qml"
    printf 'marble_phone_graphics_cleanup=finished|logs=%s\n' "$work"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
chmod 0755 "$work"
printf 'marble_phone_graphics_log_dir=%s\n' "$work"
dmesg | tail -n 120 > "$work/kernel-before.log" 2>/dev/null || :

if [ -z "$touch_device" ] && [ ! -d /sys/module/evdev ]; then
    printf '%s\n' evdev > "$work/evdev.conf"
    if [ -x /usr/lib/systemd/systemd-modules-load ]; then
        /usr/lib/systemd/systemd-modules-load "$work/evdev.conf" > "$work/evdev.log" 2>&1 || :
    fi
    if [ ! -d /sys/module/evdev ] && [ -n "$evdev_file" ]; then
        evdev_sha=62c2edfe39406a25ecf2dc8d8ab55fa2134042ec47ccec24446882e58fbd9945
        actual=$(sha256sum < "$evdev_file") || fail evdev-file-unreadable
        [ "${actual%% *}" = "$evdev_sha" ] || fail mismatched-evdev-module
        /marble-net/.watchdog/busybox insmod "$evdev_file" >> "$work/evdev.log" 2>&1 || fail evdev-insmod
    fi
fi
for attempt in 1 2 3 4 5; do
    find_touch
    [ -z "$touch_device" ] || break
    sleep 1
done
[ -n "$touch_device" ] || fail goodix-event-node-missing

grant_device_access()
{
    node=$1
    original=$(stat -c '%g %a' "$node") || return 1
    printf '%s %s\n' "$node" "$original" >> "$device_access"
    chgrp "$2" "$node" && chmod "$3" "$node"
}

# The dedicated boot may lack udev's seat permissions. Grant only the
# verified nodes to the same trusted groups specified on the trial unit.
grant_device_access "$card_name" video 0660 || fail kms-device-access
grant_device_access "$render_node" render 0660 || fail render-device-access
grant_device_access "$touch_device" input 0640 || fail touch-device-access

if ! id defaultuser >/dev/null 2>&1; then
    if getent passwd 100000 >/dev/null; then fail sailfish-user-id-already-in-use; fi
    useradd --uid 100000 --gid users --no-user-group --no-create-home --no-log-init \
        --home-dir "$work/session/home" --shell /sbin/nologin defaultuser || fail create-temporary-sailfish-user
    temporary_user=1
fi
uid=$(id -u defaultuser)
[ "$uid" -ne 0 ] || fail invalid-sailfish-user
mkdir -p "$work/payload" "$work/session/home/.config" "$work/session/runtime" "$work/boot-status" "$work/dconf-db"
touch "$work/session/home/.config/jolla-startupwizard-usersession-done"
chown -R "$uid:$(id -g defaultuser)" "$work/session"
# The stock launcher waits for this boot marker. Bind it into only the trial unit.
touch "$work/boot-status/init-done"
chmod 0755 "$work/boot-status"
chmod 0644 "$work/boot-status/init-done"
# R5 ships dconf keyfiles. Compile the real defaults in the trial's private copy.
cp -a /etc/dconf/db/. "$work/dconf-db"
chmod 0755 "$work/dconf-db"
dconf update "$work/dconf-db" > "$work/dconf-update.log" 2>&1 || fail compile-stock-dconf-defaults
for database in vendor vendor-variant nemo; do
    [ -s "$work/dconf-db/$database" ] || fail missing-stock-dconf-database
    chmod 0644 "$work/dconf-db/$database"
done
extra_bind=
if [ "$no_sim_mode" = 1 ]; then
    owner=$(dbus-send --system --print-reply --reply-timeout=2000 --dest=org.freedesktop.DBus \
        / org.freedesktop.DBus.NameHasOwner string:org.ofono) || fail query-telephony-owner
    printf '%s\n' "$owner" | grep -Fq 'boolean false' || fail telephony-service-in-use
    lock=/usr/share/lipstick-jolla-home-qt5/lockscreen/LockScreen.qml
    grep -Fq 'PinQueryAgent.simStatus != PinQueryAgent.SimUndefined' "$lock" || fail unexpected-lockscreen-sim-gate
    # The dedicated RAM image provisioned no telephony service. Keep the
    # normal device lock behavior while treating the missing SIM as NoSim.
    sed 's/PinQueryAgent\.simStatus/PinQueryAgent.NoSim/g' "$lock" > "$work/LockScreen.qml"
    chmod 0644 "$work/LockScreen.qml"
    extra_bind=" $work/LockScreen.qml:$lock"
    printf '%s\n' 'marble_phone_graphics_lock=prepared|mode=no-telephony-no-sim|scope=trial-unit'
fi

if command -v tar >/dev/null 2>&1; then
    tar -xzf "$archive" -C "$work/payload"
else
    /marble-net/.watchdog/busybox tar -xzf "$archive" -C "$work/payload"
fi
gpu=$work/payload/marble-gpu
qt=$work/payload/marble-direct-qt
sed -e "s|/dev/dri/card0|$card_name|" -e "s|\"DSI1\"|\"$qt_connector\"|" \
    -e 's|"adaptiveRefresh": true|"adaptiveRefresh": false|' \
    "$qt/kms.json" > "$work/payload/kms.json"
sed "s|/marble-gpu/lib/|$gpu/lib/|" "$gpu/share/vulkan/icd.d/marble-freedreno.json" > "$work/payload/icd.json"
chmod 0755 "$work/payload"
chmod 0644 "$work/payload/kms.json" "$work/payload/icd.json"

cat > "$work/launch" <<'SH'
#!/bin/sh
set -eu
work=$1
card=$2
render=$3
touch=$4
client_renderer=$5
exec >> "$work/lipstick.log" 2>&1
for node in "$card" "$render"; do
    if [ ! -r "$node" ] || [ ! -w "$node" ]; then
        printf 'marble_phone_graphics_device_access=blocked|node=%s\n' "$node" >&2
        exit 1
    fi
done
if [ ! -r "$touch" ]; then
    printf 'marble_phone_graphics_device_access=blocked|node=%s\n' "$touch" >&2
    exit 1
fi
gpu=$work/payload/marble-gpu
qt=$work/payload/marble-direct-qt
unset QT_QPA_GENERIC_PLUGINS QT_QUICK_BACKEND MESA_VK_WSI_DEBUG LIBGL_ALWAYS_SOFTWARE WAYLAND_DISPLAY
export HOME="$work/session/home" XDG_RUNTIME_DIR="$work/session/runtime"
export XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share"
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
test -r /run/systemd/boot-status/init-done

# The private bus has no user systemd manager to activate these shipped services.
/usr/libexec/dconf-service &
/usr/libexec/sailfish-homescreen-services &
owns_name()
{
    dbus-send --session --print-reply --reply-timeout=1000 --dest=org.freedesktop.DBus \
        / org.freedesktop.DBus.NameHasOwner "string:$1" | grep -Fq 'boolean true'
}
for _ in 1 2 3; do
    if owns_name ca.desrt.dconf && owns_name com.jolla.lipstick.ConnectionSelector; then break; fi
    sleep 1
done
if owns_name ca.desrt.dconf && owns_name com.jolla.lipstick.ConnectionSelector; then
    printf '%s\n' 'marble_phone_graphics_session_helpers=ready|dconf=owned|homescreen=owned'
else
    printf '%s\n' 'marble_phone_graphics_session_helpers=blocked|reason=missing-private-bus-owner'
fi

export QT_QPA_PLATFORM=eglfs QT_QPA_EGLFS_INTEGRATION=eglfs_kms EGL_PLATFORM=drm
export QT_QPA_EGLFS_KMS_CONFIG="$work/payload/kms.json" QT_QPA_EGLFS_HIDECURSOR=1
export QT_QPA_EGLFS_NO_LIBINPUT=1 QT_QPA_EVDEV_TOUCHSCREEN_PARAMETERS="$touch"
export QT_PLUGIN_PATH="$qt/plugins" LD_LIBRARY_PATH="$gpu/lib:$qt/lib"
export GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink LIBGL_DRIVERS_PATH="$gpu/lib/dri"
export GBM_BACKENDS_PATH="$gpu/lib/gbm"
export VK_DRIVER_FILES="$work/payload/icd.json" VK_ICD_FILENAMES="$work/payload/icd.json"
export QSG_INFO=1 QSG_RENDER_LOOP=threaded QT_LOGGING_TO_CONSOLE=1
# Scope this environment to clients activated by the private session bus.
if (
    export QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=wayland-0 QT_WAYLAND_DISABLE_WINDOWDECORATION=1
    export QT_WAYLAND_CLIENT_BUFFER_INTEGRATION=wayland-egl
    if [ "$client_renderer" = softpipe ]; then
        export GALLIUM_DRIVER=softpipe LIBGL_ALWAYS_SOFTWARE=1
        set --
    else
        export MESA_VK_WSI_DEBUG=sw LIBGL_ALWAYS_SOFTWARE=0
        set -- MESA_LOADER_DRIVER_OVERRIDE LIBGL_DRIVERS_PATH VK_DRIVER_FILES VK_ICD_FILENAMES MESA_VK_WSI_DEBUG
    fi
    dbus-update-activation-environment \
        HOME XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_RUNTIME_DIR \
        DBUS_SYSTEM_BUS_ADDRESS QT_QPA_PLATFORM WAYLAND_DISPLAY QT_WAYLAND_DISABLE_WINDOWDECORATION \
        QT_WAYLAND_CLIENT_BUFFER_INTEGRATION LD_LIBRARY_PATH GALLIUM_DRIVER LIBGL_ALWAYS_SOFTWARE \
        QSG_INFO QT_LOGGING_TO_CONSOLE "$@"
); then
    printf 'marble_phone_graphics_client_activation=ready|renderer=%s|integration=wayland-egl\n' "$client_renderer"
else
    printf '%s\n' 'marble_phone_graphics_client_activation=unavailable'
fi
printf '%s\n' "$$" > "$work/session/lipstick.pid"
exec /usr/bin/lipstick --wayland-socket-name "$XDG_RUNTIME_DIR/wayland-0"
SH
chmod 0644 "$work/launch"

has_open_node()
{
    for fd in "/proc/$1/fd/"*; do
        if [ "$(readlink "$fd" 2>/dev/null)" = "$2" ]; then return 0; fi
    done
    return 1
}

touch "$work/lipstick.log"
chown "$uid:$(id -g defaultuser)" "$work/lipstick.log"

unit_requested=1
systemd-run --unit="$unit" --property=DefaultDependencies=no --property=User=defaultuser \
    --property='SupplementaryGroups=video render input' --property=KillMode=control-group \
    --property=TimeoutStopSec=5s --property="RuntimeMaxSec=$((seconds + 8))s" \
    --property="BindReadOnlyPaths=$work/boot-status:/run/systemd/boot-status $work/dconf-db:/etc/dconf/db$extra_bind" \
    /usr/bin/env -i PATH="$PATH" LC_ALL=C USER=defaultuser LOGNAME=defaultuser \
    /usr/bin/dbus-run-session -- /bin/sh "$work/launch" "$work" "$card_name" "$render_node" "$touch_device" "$client_renderer" || fail launch-transient-unit

ready=0
attempt=0
while [ "$attempt" -lt "$seconds" ]; do
    systemctl is-active --quiet "$unit" || fail lipstick-unit-exited
    if [ "$ready" = 0 ] && [ -S "$work/session/runtime/wayland-0" ] && [ -s "$work/session/lipstick.pid" ]; then
        pid=$(cat "$work/session/lipstick.pid")
        case "$pid" in ''|*[!0-9]*) fail invalid-lipstick-pid ;; esac
        if [ "$(readlink "/proc/$pid/exe" 2>/dev/null)" = /usr/bin/lipstick ] &&
            grep -Fq "/$unit" "/proc/$pid/cgroup" 2>/dev/null &&
            has_open_node "$pid" "$card_name" && has_open_node "$pid" "$render_node" &&
            grep -Eq 'GL_RENDERER:.*zink.*Turnip.*Adreno' "$work/lipstick.log" &&
            grep -Eq 'marble_direct_kms=page-flipped\|connector=[1-9][0-9]*\|crtc=[1-9][0-9]*\|fb=[1-9][0-9]*\|' "$work/lipstick.log"; then
            printf 'marble_phone_graphics_lipstick=ready|pid=%s|connector=%s|renderer=turnip-msm|page_flip=observed|wayland_socket=yes|touch_device=%s|interaction=unverified\n' \
                "$pid" "$connector_name" "$touch_device" | tee "$work/result.log"
            ready=1
        fi
    fi
    sleep 1
    attempt=$((attempt + 1))
done
[ "$ready" = 1 ] || fail no-accelerated-lipstick-page-flip
