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

[ "$(findmnt -nr -o FSTYPE --target /)" = ext4 ] && [ -f /run/marble-hardware ] ||
    fail sidecar-root-required
/usr/libexec/marble-hadk2-dual/prod/marble-official/assert-lv / root
test -f /run/marble-hardware
[ -f /run/marble-hardware ] && [ -f /run/marble-hardware ] ||
    fail marble-hardware-required
[ "$(uname -r)" = 7.2.8-marble-hadk2 ] || fail hardware-kernel
[ "$(cat /sys/module/msm/parameters/marble_sde_compat)" = Y ] &&
    [ -c /dev/kgsl-3d0 ] && [ -c /dev/dma_heap/system ] || fail hardware-preparation

stage=/run/marble-hwc2-session
bb=/usr/libexec/marble-official/busybox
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
# The Android start barrier must publish the live, boot-owned config bind.
/usr/libexec/marble-hadk2-dual/prod/marble-startup/prepare-graphics.sh verify || fail android-graphics-preparation
android_memfd() { "$bb" timeout -k 1 2 lxc-attach -n android --clear-env -- "$@" </dev/null; }
read -r memfd_uptime _ < /proc/uptime
memfd_deadline=$(( ${memfd_uptime%%.*} + 15 ))
memfd_attempts=0
while :; do
    memfd_attempts=$((memfd_attempts + 1))
    memfd_pid=$("$bb" timeout -k 1 2 lxc-info -n android -pH) || fail android-memfd-session-query
    [ "$memfd_pid" = "$android_pid" ] || fail android-memfd-session-changed
    memfd_value=$(android_memfd /system/bin/getprop sys.use_memfd) || memfd_value=unavailable
    if [ "$memfd_value" != true ]; then
        android_memfd /system/bin/setprop sys.use_memfd true || :
        memfd_value=$(android_memfd /system/bin/getprop sys.use_memfd) || memfd_value=unavailable
    fi
    [ "$memfd_value" != true ] || break
    read -r memfd_uptime _ < /proc/uptime
    [ "${memfd_uptime%%.*}" -lt "$memfd_deadline" ] || fail android-memfd-readiness-timeout
    sleep 0.25
done
printf 'marble_hwc2_memfd=ready|boot_id=%s|attempts=%s|prepared=verified\n' "$boot" "$memfd_attempts"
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
EGL_PLATFORM=null "$bb" timeout -k 2 15 "/usr/libexec/marble-hadk2-dual/egl-probe-725" > "$stage/egl.log" 2>&1 &&
    grep -Eq '^marble_adreno_pbuffer=ready[|]renderer=Adreno [(]TM[)] (725|730)[|]rgba=255,64,128,255$' \
        "$stage/egl.log" || fail vendor-egl
"$bb" timeout -k 2 16 "$tools/hwc2-probe" hwc2 > "$stage/hwc2.log" 2>&1 &&
    grep -Fxq 'marble_halium_hwc2=ready|display=0|mode=1080x2400|vsync_ns=8333333' \
        "$stage/hwc2.log" || fail vendor-hwc2
[ "$(lxc-info -n android -pH)" = "$android_pid" ] || fail android-session-changed

uid=$(awk '$1 == "UID_MIN" {print $2; exit}' /etc/login.defs)
[ "$uid" = 100000 ] || fail sailfish-default-uid
/usr/libexec/marble-hadk2-dual/prod/marble-official/assert-lv /home home
if ! getent passwd defaultuser >/dev/null; then
    groupadd -fg "$uid" defaultuser
    useradd --uid "$uid" --gid defaultuser --groups users,privileged --create-home --no-log-init --shell /bin/sh defaultuser
fi
[ "$(id -u defaultuser)" = "$uid" ] || fail sailfish-default-user
if systemctl is-active --quiet start-user-session.service "autologin@$uid.service" "user@$uid.service"; then
    fail existing-user-session
fi

printf 'marble_halium_hwc_probe=ready|scope=binder-gralloc-hwc2-mode-adreno-egl-goodix|boot_id=%s|android_pid=%s\n' \
    "$boot" "$android_pid" > "$stage/proof"
MARBLE_HWC_TOUCH_DEVICE="$touch_device" /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-hwc2/start-sailfish-ui.sh hwc2 ||
    fail stock-session-start
