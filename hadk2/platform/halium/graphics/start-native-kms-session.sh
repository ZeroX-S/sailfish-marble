#!/bin/sh
# Select the verified private v9 EGLFS/KMS renderer for this RAM session.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022

fail()
{
    printf 'marble_halium_native_session=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$#" -eq 1 ] || fail supply-private-renderer-archive
[ "$(id -u)" = 0 ] || fail root-required
[ "$(findmnt -nr -o FSTYPE --target /)" = tmpfs ] &&
    [ -f /run/marble-halium-dedicated-kernel ] || fail dedicated-ram-root-required
grep -Fxq 'VERSION_ID=5.3.0.26' /etc/sailfish-release || fail unexpected-sailfish-release
if [ ! -f /run/marble-halium-enable ] || [ ! -r /etc/marble-halium/images.sha256 ] ||
    [ ! -f /var/lib/lxc/android/android-rootfs.img ] || [ ! -f /var/lib/lxc/android/vendor.img ]; then
    fail staged-api32-images-required
fi
readiness=/sys/class/drm/card0-DSI-1
if ! grep -Fxq connected "$readiness/status" ||
    ! grep -Eq '^1080x2400(x[1-9][0-9]*(vid|cmd)?)?$' "$readiness/modes"; then
    fail prepare-v9-display-module-first
fi
touch_device=$(readlink -f /dev/input/marble-touch) || fail goodix-link-missing
if [ ! -c "$touch_device" ] || ! grep -Fxq goodix_ts "/sys/class/input/${touch_device##*/}/device/name"; then
    fail verify-goodix-input-first
fi
[ -c /dev/dri/card0 ] && [ -c /dev/kgsl-3d0 ] && [ -c /dev/dma_heap/system ] ||
    fail graphics-device-missing

archive=$1
digest=090a6f6b9bea4dd84bf3cd7b4cd1ede485fd5fee69cf47ca2a91136934426aaf
printf '%s  %s\n' "$digest" "$archive" | sha256sum -c - || fail private-renderer-hash
installed=/run/marble-native-kms-renderer.sha256
if [ -e /marble-gpu ] || [ -e /marble-direct-qt ]; then
    grep -Fxq "$digest" "$installed" || fail existing-private-renderer-unowned
else
    if command -v tar >/dev/null 2>&1 &&
        tar --no-same-owner --no-overwrite-dir -tzf "$archive" >/dev/null 2>&1; then
        tar --no-same-owner --no-overwrite-dir -xzf "$archive" -C / ||
            fail extract-private-renderer
    else
        # BusyBox supports -o but lacks --no-overwrite-dir. Extract the
        # pinned archive privately and publish only its two private trees.
        (
            umask 077
            stage=$(mktemp -d /.marble-renderer.XXXXXXXX) || exit 1
            trap 'rm -rf -- "$stage"' EXIT
            busybox=/marble-net/.watchdog/busybox
            [ -x "$busybox" ] || busybox=$(command -v busybox) || exit 1
            "$busybox" tar -xozf "$archive" -C "$stage" || exit 1
            for name in marble-gpu marble-direct-qt; do
                [ -d "$stage/$name" ] && [ ! -L "$stage/$name" ] &&
                    [ ! -e "/$name" ] && [ ! -L "/$name" ] || exit 1
            done
            for name in marble-gpu marble-direct-qt; do
                mv -T "$stage/$name" "/$name" || exit 1
            done
        ) || fail extract-private-renderer
    fi
    printf '%s\n' "$digest" > "$installed"
fi

uid=$(id -u defaultuser)
runtime=/run/user/$uid
bus=$runtime/dbus/user_bus_socket
uctl()
{
    runuser -u defaultuser -- env XDG_RUNTIME_DIR="$runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$bus" systemctl --user "$@"
}

if [ -S "$bus" ]; then uctl stop lipstick.service || fail stop-lipstick; fi
systemctl stop droid-hal-init.service mount-android.service || fail stop-hwc-lxc
rm -f /run/marble-halium-enable-graphics
for node in /dev/dri/card0 /dev/dri/renderD128 /dev/kgsl-3d0 /dev/dma_heap/system "$touch_device"; do
    if [ -c "$node" ]; then chown "$uid" "$node"; fi
done

compositor=/usr/lib/systemd/user/lipstick.service.d
mkdir -p "$compositor" /run/systemd/system/dsme.service.d
rm -f "$compositor/90-marble-hwc2.conf"
cat > /run/marble-lipstick-eglfs.env <<'ENV'
export QT_QPA_PLATFORM=eglfs QT_QPA_EGLFS_INTEGRATION=eglfs_kms
export QT_QPA_EGLFS_KMS_CONFIG=/marble-direct-qt/kms.json QT_QPA_EGLFS_HIDECURSOR=1
export QT_QPA_EGLFS_NO_LIBINPUT=1 QT_QPA_EVDEV_TOUCHSCREEN_PARAMETERS=/dev/input/marble-touch
export QT_PLUGIN_PATH=/marble-direct-qt/plugins EGL_PLATFORM=drm
export LD_LIBRARY_PATH=/marble-gpu/lib:/marble-direct-qt/lib QT_WAYLAND_COMPOSITOR_NO_THROTTLE=1
export GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink LIBGL_DRIVERS_PATH=/marble-gpu/lib/dri
export VK_DRIVER_FILES=/marble-gpu/share/vulkan/icd.d/marble-freedreno.json
export VK_ICD_FILENAMES=/marble-gpu/share/vulkan/icd.d/marble-freedreno.json
export QSG_RENDER_LOOP=threaded QT_QPA_GENERIC_PLUGINS=marblecoveralpha
unset MESA_VK_WSI_DEBUG
ENV
cat > "$compositor/95-marble-native-proof.conf" <<'UNIT'
[Service]
ExecStart=
ExecStart=/bin/sh -c '. /run/marble-lipstick-eglfs.env; exec /usr/bin/lipstick --wayland-socket-name /run/display/wayland-0 --systemd'
UNIT
cat > /run/systemd/system/dsme.service.d/90-marble-ram-safe.conf <<'UNIT'
[Unit]
StartLimitAction=none
[Service]
Restart=no
UNIT
chmod 0644 /run/marble-lipstick-eglfs.env "$compositor/95-marble-native-proof.conf"

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
sh "$here/start-sailfish-ui.sh" native-kms || fail stock-session-bootstrap
grep -Fxq BOOTSTATE=USER /run/systemd/boot-status/bootstate || fail bootstate-not-user
systemctl start dsme.service || fail dsme-required-for-mce
systemctl is-active --quiet dsme.service || fail dsme-inactive

attempt=0
until [ -S "$bus" ]; do
    [ "$attempt" -lt 20 ] || fail user-bus-timeout
    sleep 1
    attempt=$((attempt + 1))
done
uctl daemon-reload
uctl reset-failed lipstick.service || :
uctl start --no-block lipstick.service
systemctl start droid-hal-init.service || fail api32-lxc-start
systemctl is-active --quiet droid-hal-init.service || fail api32-lxc-not-running
[ -r /run/marble-halium/android.conf ] || fail android-container-config-missing
container_pid=$(lxc-info -n android -pH) || fail android-container-pid-missing
case "$container_pid" in ''|0|1|*[!0-9]*) fail android-container-pid-missing ;; esac
if grep -Eq '^lxc[.]mount[.]entry[[:space:]]*=.*[/ ]dri([/[:space:]]|$)' /run/marble-halium/android.conf ||
    [ -c "/proc/$container_pid/root/dev/dri/card0" ]; then
    fail android-container-has-drm-grant
fi

mce()
{
    dbus-send --system --print-reply --reply-timeout=3500 --dest=com.nokia.mce /com/nokia/mce/request "com.nokia.mce.request.$1"
}
mce req_display_state_on >/dev/null || fail mce-display-on-request
mce req_display_blanking_pause >/dev/null || fail mce-blanking-pause-request
sleep 2
mce get_display_status | grep -Fq 'string "on"' || fail mce-display-remains-off
[ "$(cat /sys/class/backlight/panel0-backlight/brightness)" -gt 0 ] ||
    fail panel-brightness-is-zero
grep -Fxq enabled "$readiness/enabled" || fail dsi-not-enabled

pid=$(uctl show -p MainPID lipstick.service)
pid=${pid#MainPID=}
case "$pid" in ''|0|*[!0-9]*) fail lipstick-pid-missing ;; esac
[ -S /run/display/wayland-0 ] || fail wayland-display-socket-missing
journalctl -b --no-pager _SYSTEMD_USER_UNIT=lipstick.service "_PID=$pid" |
    grep -Fq 'marble_direct_kms=page-flipped|' || fail no-native-kms-page-flip
printf 'marble_halium_native_session=ready|renderer=v9-private-eglfs-kms|dsi=1080x2400|panel=on|page_flip=observed\n'
