#!/bin/sh
# Start the shipped Sailfish login/session units for a selected RAM renderer.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022

[ -f /run/marble-hardware ]
renderer=${1:-hwc2}
sidecar=no
system_units=/etc/systemd/system
user_units=/usr/lib/systemd/user
environment=/etc/sysconfig/nemo-mobile-hw
case "$(findmnt -nr -o FSTYPE --target /)" in
    tmpfs) ;;
    ext4)
        [ "$renderer" = hwc2 ] && [ -f /run/marble-hardware ]
        test -f /run/marble-hardware
        [ -f /run/marble-hardware ]
        /usr/libexec/marble-hadk2-dual/prod/marble-official/assert-lv / root
        sidecar=yes
        system_units=/run/systemd/system
        user_units=/run/systemd/user
        environment=/run/marble-hwc2-session/nemo-mobile-hw
        ;;
    *) exit 1 ;;
esac
case "$renderer" in
    hwc2)
        [ "$(systemctl is-active droid-hal-init.service)" = active ]
        proof=marble_halium_hwc_probe=ready\|scope=binder-gralloc-hwc2-mode-adreno-egl-goodix
        if [ "$sidecar" = yes ]; then
            boot=$(cat /proc/sys/kernel/random/boot_id)
            android_pid=$(lxc-info -n android -pH)
            [ "$android_pid" -gt 1 ]
            grep -Fxq "$proof|boot_id=$boot|android_pid=$android_pid" \
                /run/marble-hwc2-session/proof
        else
            grep -Fxq "$proof" /run/marble-halium-hwc-proof.log
        fi
        ;;
    native-kms)
        [ -f /usr/lib/systemd/user/lipstick.service.d/95-marble-native-proof.conf ]
        ;;
    *) exit 2 ;;
esac

uid=$(awk '$1 == "UID_MIN" {print $2; exit}' /etc/login.defs)
case "$uid" in ''|*[!0-9]*) exit 1 ;; esac

mkdir -p "$system_units/user@$uid.service.d" "$system_units/autologin@$uid.service.d"
compositor=$user_units/lipstick.service.d
mkdir -p "$compositor" "$(dirname "$environment")" /run/display /run/systemd/boot-status
if [ "$sidecar" = yes ]; then
    [ "$(id -u defaultuser)" = "$uid" ]
    chown "$uid:$(id -g defaultuser)" /run/display
else
    chown "$uid:$uid" /run/display
fi
chmod 0755 /run/display "$compositor"

user_unit="$system_units/user@$uid.service.d/90-marble-no-vt.conf"
cat > "$user_unit" <<'UNIT'
[Service]
TTYPath=
UNIT
if [ "$sidecar" = yes ]; then
    printf 'EnvironmentFile=%s\n' "$environment" >> "$user_unit"
fi
autologin="$system_units/autologin@$uid.service.d/90-marble-environment.conf"
cat > "$autologin" <<UNIT
[Service]
TTYPath=
Environment=XDG_SEAT=seat0 XDG_SESSION_TYPE=wayland XDG_SESSION_CLASS=user
EnvironmentFile=$environment
Environment=XDG_RUNTIME_DIR=/run/user/$uid
Environment=DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/dbus/user_bus_socket
UNIT
if [ -c /dev/tty0 ] && [ -c /dev/tty7 ]; then
    printf '%s\n' 'TTYPath=/dev/tty7' 'Environment=XDG_VTNR=7' >> "$autologin"
fi
cat > "$environment" <<'ENV'
WAYLAND_DISPLAY=../../display/wayland-0
QT_QPA_PLATFORM=wayland
EGL_PLATFORM=wayland
QT_IM_MODULE=Maliit
QT_WAYLAND_DISABLE_WINDOWDECORATION=1
GST_PLUGIN_FEATURE_RANK=droidaenc:0,avenc_aac:300
ENV
if [ "$renderer" = hwc2 ]; then
    touch_device=${MARBLE_HWC_TOUCH_DEVICE:-/dev/input/marble-touch}
    [ -c "$touch_device" ]
    lipstick_unit="$compositor/90-marble-hwc2.conf"
    if [ "$sidecar" = yes ]; then
        case "$touch_device" in /dev/input/event[0-9]*) ;; *) exit 1 ;; esac
        case "${touch_device#/dev/input/event}" in *[!0-9]*) exit 1 ;; esac
    fi
    /usr/libexec/marble-halium-hwc2/generate-lipstick-dropin.sh "$touch_device" "$lipstick_unit"

    if [ -r /sys/class/misc/ashmem/dev ]; then
        ashmem=$(cat /sys/class/misc/ashmem/dev)
        [ -c /dev/ashmem ]
        [ "$(stat -Lc '%t:%T' /dev/ashmem)" = "$(printf '%x:%x' "${ashmem%:*}" "${ashmem#*:}")" ]
        chown "$uid":0 /dev/ashmem
        chmod 0600 /dev/ashmem
    else
        bb=/usr/libexec/marble-official/busybox
        [ "$("$bb" timeout -k 1 6 lxc-attach -n android --clear-env -- \
            /system/bin/getprop sys.use_memfd </dev/null)" = true ]
    fi
    chown "$uid" /dev/kgsl-3d0 /dev/dma_heap/system "$(readlink -f "$touch_device")"
fi
chmod 0644 "$environment"
systemctl daemon-reload
/usr/bin/dconf update
