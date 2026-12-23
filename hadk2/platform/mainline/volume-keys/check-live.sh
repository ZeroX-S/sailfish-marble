#!/bin/sh
# Read-only check of the running session, not just the package on disk.
set -eu
export LC_ALL=C
owner() { /usr/libexec/marble-official/busybox timeout -k 1 5 runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"; }
rpm -V adaptation-marble-volume-keys pulseaudio-modules-nemo-parameters pulseaudio-modules-nemo-mainvolume pulseaudio-modules-nemo-stream-restore
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
ui=$(pidof lipstick)
pa=$(pidof pulseaudio)
for dev in voldown volup; do
    node=$(readlink -f "/dev/input/marble-$dev")
    [ -c "$node" ]
    case "$dev" in
        voldown) name=pmic_resin;mask='4000000000000 0';;
        volup) name=gpio-keys;mask='8000000000000 0';;
    esac
    path=/sys/class/input/$(basename "$node")/device
    [ "$(cat "$path/name")" = "$name" ]
    [ "$(cat "$path/capabilities/key")" = "$mask" ]
    owner test -r "$node"
    printf '%s=%s|driver=%s\n' "$dev" "$node" "$name"
    fuser "$node" 2>&1 |tr ' ' '\n' |grep -Fxq "$ui" || {
        echo "pending_lipstick_restart_or_reader_missing=$dev"; exit 4;
    }
done
for plug in keyboard touch; do
    grep -Fq "libqevdev$plug" /proc/"$ui"/maps
done
modules=$(owner pactl list short modules|awk '{print $2}')
for module in module-meego-parameters module-meego-mainvolume module-marble-media-role module-match module-stream-restore-nemo module-marble-voicecall module-marble-jack-policy module-alsa-card; do
    [ "$(printf '%s\n' "$modules"|grep -Fxc "$module")" = 1 ] || { echo "module_missing=$module";exit 5; }
done
if printf '%s\n' "$modules" |grep -Fxq module-stream-restore; then exit 6;fi
for prop in StepCount CurrentStep MediaState CallState;do
    echo "$prop"
    owner dbus-send --peer=unix:path=/run/user/100000/pulse/dbus-socket --print-reply /com/meego/mainvolume2 org.freedesktop.DBus.Properties.Get string:com.Meego.MainVolume2 "string:$prop" |grep 'variant'
done
printf 'volume_session=ready|lipstick=%s|pulse=%s|actual_press=not-tested\n' "$ui" "$pa"
