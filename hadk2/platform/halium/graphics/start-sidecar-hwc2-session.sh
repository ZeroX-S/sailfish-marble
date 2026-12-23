#!/bin/sh
# Bring up the stock Sailfish session after verifying the live Halium HWC2 backend.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 022

fail()
{
    printf 'marble_hwc2_session=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$(findmnt -nr -o FSTYPE --target /)" = ext4 ] && [ -s /marble-net/sidecar-root ] ||
    fail sidecar-root-required
case "$(findmnt -nr -o SOURCE --target /)" in /dev/loop[0-9]*) ;; *) fail sidecar-root-required ;; esac
read -r _ profile board < /marble-net/mainline-identity || fail boot-profile
[ "$profile:$board" = physical:marble ] && [ -f /run/marble-halium-dedicated-kernel ] ||
    fail marble-hardware-required
[ "$(uname -r)" = 7.2.8 ] || fail hardware-kernel
[ "$(cat /sys/module/msm/parameters/marble_sde_compat)" = Y ] &&
    [ -c /dev/kgsl-3d0 ] && [ -c /dev/dma_heap/system ] || fail hardware-preparation

stage=/run/marble-hwc2-session
bb=/marble-net/.watchdog/busybox
tools=/usr/libexec/marble-halium-hwc2
install -d -m 0755 "$stage"
test "$(findmnt -nr -o FSTYPE --target "$stage")" = tmpfs || fail runtime-filesystem
rm -f -- "$stage/proof"
boot=$(cat /proc/sys/kernel/random/boot_id)
android_pid=$(lxc-info -n android -pH)
case "$android_pid" in ''|*[!0-9]*) fail android-session ;; esac
[ "$android_pid" -gt 1 ] && systemctl is-active --quiet droid-hal-init.service ||
    fail android-session
if "$bb" pidof lipstick >/dev/null; then fail existing-lipstick-session; fi

touch_device=
for event in /sys/class/input/event*; do
    [ -r "$event/device/name" ] || continue
    case "$(cat "$event/device/name")" in
        goodix_ts|'Goodix Berlin Capacitive TouchScreen') ;;
        *) continue ;;
    esac
    [ -z "$touch_device" ] || fail multiple-goodix-devices
    touch_device=/dev/input/${event##*/}
    [ -c "$touch_device" ] || fail missing-goodix-node
    IFS=: read -r major minor < "$event/dev" || fail goodix-device-number
    [ "$(stat -Lc '%t:%T' "$touch_device")" = "$(printf '%x:%x' "$major" "$minor")" ] ||
        fail goodix-device-number
done
[ -n "$touch_device" ] || fail missing-goodix-node

android() { "$bb" timeout -k 2 8 lxc-attach -n android --clear-env -- "$@" </dev/null; }
if [ "$(android /system/bin/getprop sys.use_memfd)" != true ]; then
    prepare=/run/marble-hwc2-prepare
    [ -f "$prepare/config-bound" ] && [ "$(cat "$prepare/boot-id")" = "$boot" ] ||
        fail android-memfd
    android /system/bin/setprop sys.use_memfd true &&
        [ "$(android /system/bin/getprop sys.use_memfd)" = true ] || fail android-memfd
fi
for service in vendor.qti.hardware.display.allocator vendor.qti.hardware.display.composer; do
    [ "$(android /system/bin/getprop "init.svc.$service")" = running ] ||
        android /system/bin/setprop ctl.start "$service" || fail android-display-service
done
for _ in 1 2 3 4 5 6 7 8; do
    if android /system/bin/lshal list -i > "$stage/display-hal.log" 2>&1 &&
        grep -Fxq 'android.hardware.graphics.composer@2.4::IComposer/default' "$stage/display-hal.log" &&
        grep -Fxq 'android.hardware.graphics.allocator@4.0::IAllocator/default' "$stage/display-hal.log"; then
        break
    fi
    sleep 1
done
grep -Fxq 'android.hardware.graphics.composer@2.4::IComposer/default' "$stage/display-hal.log" &&
    grep -Fxq 'android.hardware.graphics.allocator@4.0::IAllocator/default' "$stage/display-hal.log" ||
    fail display-hal-registration

"$bb" timeout -k 2 12 "$tools/hwc2-probe" gralloc > "$stage/gralloc.log" 2>&1 &&
    grep -Eq '^marble_halium_gralloc=ready\|width=64\|height=64\|stride=[0-9]+\|readback=114477ff$' \
        "$stage/gralloc.log" || fail vendor-gralloc
EGL_PLATFORM=null "$bb" timeout -k 2 15 "$tools/egl-probe" > "$stage/egl.log" 2>&1 &&
    grep -Fxq 'marble_adreno_pbuffer=ready|renderer=Adreno (TM) 730|rgba=255,64,128,255' \
        "$stage/egl.log" || fail vendor-egl
"$bb" timeout -k 2 16 "$tools/hwc2-probe" hwc2 > "$stage/hwc2.log" 2>&1 &&
    grep -Fxq 'marble_halium_hwc2=ready|display=0|mode=1080x2400|vsync_ns=8333333' \
        "$stage/hwc2.log" || fail vendor-hwc2
[ "$(lxc-info -n android -pH)" = "$android_pid" ] || fail android-session-changed

uid=$(awk '$1 == "UID_MIN" {print $2; exit}' /etc/login.defs)
[ "$uid" = 100000 ] || fail sailfish-default-uid
if ! getent passwd defaultuser >/dev/null; then
    groupadd -fg "$uid" defaultuser
    useradd --uid "$uid" --gid defaultuser --groups users --create-home --no-log-init --shell /bin/sh defaultuser
fi
[ "$(id -u defaultuser)" = "$uid" ] || fail sailfish-default-user
if systemctl is-active --quiet start-user-session.service "autologin@$uid.service" "user@$uid.service"; then
    fail existing-user-session
fi

# The installed Marble V9 owner has this role for the stock Settings APIs.
if [ -s /marble-net/sidecar-root ] && [ ! -e /marble-net/sidecar-storage ]; then
    root_source=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
    case "$root_source" in /dev/loop[0-9]*' ext4') ;; *) fail private-owner-root ;; esac
    [ "$(findmnt -nr -o SOURCE,FSTYPE --target /etc/group)" = "$root_source" ] ||
        fail private-owner-groups
    getent group privileged >/dev/null || fail sailfish-privileged-group
    if ! id -nG defaultuser | tr ' ' '\n' | grep -Fxq privileged; then
        usermod -aG privileged defaultuser || fail sailfish-owner-role
    fi
    printf 'marble_sailfish_owner_role=ready|uid=%s|group=privileged\n' "$uid"
fi

# A private development home opens the desktop on its first login.
home_source=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /home || :)
case "$home_source" in
    /dev/loop[0-9]*' ext4')
        [ "${home_source%% *}" = "$(readlink -f /dev/sailfish/home)" ] || fail private-home-device
        [ "$(getent passwd defaultuser | cut -d : -f6)" = /home/defaultuser ] || fail private-home-directory
        app_config=/home/defaultuser/.config
        flag=$app_config/jolla-startupwizard-usersession-done
        [ "$(readlink -f /home/defaultuser)" = /home/defaultuser ] &&
            [ ! -L "$app_config" ] && [ ! -L "$flag" ] || fail private-home-config
        runuser -u defaultuser -- sh -c 'umask 077; mkdir -p "$1"; touch "$2"' sh "$app_config" "$flag" ||
            fail private-home-desktop
        ;;
esac

cleanup()
{
    rc=$?
    trap - EXIT
    if [ "$rc" != 0 ]; then
        rm -f -- "$stage/proof"
        "$bb" timeout -k 2 18 systemctl stop start-user-session.service "autologin@$uid.service" \
            "user@$uid.service" || :
    fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

printf 'marble_halium_hwc_probe=ready|scope=binder-gralloc-hwc2-mode-adreno-egl-goodix|boot_id=%s|android_pid=%s\n' \
    "$boot" "$android_pid" > "$stage/proof"
MARBLE_HWC_TOUCH_DEVICE="$touch_device" "$tools/start-sailfish-ui.sh" hwc2 ||
    fail stock-session-start
for _ in $(seq 1 40); do
    if [ -S /run/display/wayland-0 ] && "$bb" pidof lipstick >/dev/null; then
        printf 'marble_hwc2_session=ready|scope=stock-session-socket|boot_id=%s\n' "$boot"
        exit 0
    fi
    sleep 1
done
fail stock-session-socket
