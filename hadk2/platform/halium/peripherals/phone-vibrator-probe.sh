#!/bin/sh
set -eu
umask 077
export LC_ALL=C

[ "$#" = 1 ] || [ "$#" = 2 ]
boot=$1
mode=${2:---android}
runtime=40s
case "$mode" in
    --android|--ngfd) ;;
    --serve) runtime=infinity ;;
    *) exit 2 ;;
esac
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
case "$(cat /marble-net/mainline-identity)" in
    '7b02612010000053 physical marble'|'7b02612010000054 physical marble') ;;
    *) exit 1 ;;
esac
[ -s /marble-net/sidecar-root ]
findmnt -nr -o FSTYPE --target "$PWD" | grep -Fxq tmpfs
[ ! -e /sys/module/qcom_spmi_haptics ]
bb=/marble-net/.watchdog/busybox
of=/sys/firmware/devicetree/base/soc@0/spmi@c400000/pmic@3/haptics@f000
[ "$(tr -d '\000' < "$of/compatible")" = qcom,spmi-haptics ]
[ "$(tr -d '\000' < "$of/status")" = okay ]
[ "$(od -An -tx1 "$of/qcom,vmax-microvolt" | tr -d '[:space:]')" = 00162010 ]
[ "$(od -An -tx1 "$of/qcom,lra-period-us" | tr -d '[:space:]')" = 000016fa ]
awk 'NR==FNR { pending[$1]=1; next }
     $3 ~ /^__ksymtab_/ { sub(/^__ksymtab_/,"",$3); delete pending[$3] }
     END { for (symbol in pending) { print "missing kernel export " symbol; bad=1 } exit bad }' \
    kernel-symbols /proc/kallsyms

guest=$(lxc-info -n android -pH)
[ "$guest" -gt 1 ]
root=/proc/$guest/root
endpoint=android.hardware.vibrator.IVibrator/vibratorfeature
grep -Fxq '        <fqname>IVibrator/vibratorfeature</fqname>' \
    "$root/vendor/etc/vintf/manifest/vendor.xiaomi.hardware.vibratorfeature.service.xml"
loaded=no
attached=no
event=
trace=
trace_mount=
stage=
unit=
ngfd_dropin=
as_owner()
{
    runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"
}
android()
{
    "$bb" timeout -k 1 5 lxc-attach -n android --clear-env -- "$@" </dev/null
}
cleanup()
{
    result=$?
    trap - EXIT HUP INT TERM
    if [ -n "$ngfd_dropin" ]; then
        as_owner systemctl --user stop ngfd.service || result=1
        unlink "$ngfd_dropin" || result=1
        as_owner systemctl --user daemon-reload || result=1
    fi
    if [ -n "$trace" ]; then
        printf '0\n' > "$trace/tracing_on" || result=1
        rmdir "$trace" || result=1
    fi
    if [ -n "$trace_mount" ]; then umount "$trace_mount" || result=1; fi
    if [ -n "$unit" ]; then
        for pid in $(pidof marble-android-vibrator || :); do
            if [ "$(stat -Lc '%d:%i' "/proc/$pid/exe")" = "$(stat -c '%d:%i' "$stage/marble-android-vibrator")" ]; then
                kill -TERM "$pid" || result=1
            fi
        done
        systemctl stop "$unit" || result=1
        journalctl --no-pager -o cat -u "$unit" -n 22 || :
        if android /system/bin/service check "$endpoint" | grep -Fq ': found'; then result=1; fi
    fi
    if [ "$attached" = yes ]; then
        "$bb" timeout -k 1 5 lxc-device -n android del "$event" "$event" || result=1
        [ ! -e "$root$event" ] || result=1
    fi
    if [ -n "$stage" ]; then
        unlink "$stage/marble-android-vibrator" || result=1
        unlink "$stage/libc++_shared.so" || result=1
        rmdir "$stage" || result=1
    fi
    if [ "$loaded" = yes ]; then "$bb" rmmod qcom_spmi_haptics || result=1; fi
    if [ -n "$ngfd_dropin" ]; then
        as_owner systemctl --user start ngfd.service || result=1
    fi
    printf 'marble_halium_vibrator_cleanup|boot_id=%s|result=%s\n' "$boot" "$result"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ "$mode" = --serve ]; then trap 'exit 0' TERM; fi

[ "$(android /system/bin/id -u system)" = 1000 ]
if android /system/bin/service check "$endpoint" | grep -Fq ': found'; then exit 1; fi
"$bb" insmod qcom-spmi-haptics.ko
loaded=yes
for _ in $(seq 1 8); do
    for path in /sys/class/input/event*; do
        [ "$(cat "$path/device/name" 2>/dev/null)" = spmi_haptics ] || continue
        [ -z "$event" ] || exit 1
        event=/dev/input/${path##*/}
    done
    [ -z "$event" ] || break
    sleep 1
done
[ -n "$event" ] && [ -c "$event" ] && [ ! -e "$root$event" ] && [ ! -L "$root$event" ]
[ "$(stat -f -c %T "$root/dev")" = tmpfs ]
"$bb" timeout -k 1 5 lxc-device -n android add "$event" "$event"
attached=yes
chown 1000:1000 "$root$event"
chmod 0600 "$root$event"
[ "$(stat -c '%t:%T' "$event")" = "$(stat -c '%t:%T' "$root$event")" ]
stage=$(mktemp -d "$root/dev/.marble-vibrator.XXXXXXXX")
chmod 0755 "$stage"
install -m 0755 ./marble-android-vibrator "$stage/"
install -m 0644 ./libc++_shared.so "$stage/"
inside=${stage#"$root"}
unit=marble-halium-vibrator-${stage##*.}.service
systemd-run --quiet --unit="$unit" --property="RuntimeMaxSec=$runtime" --property=TimeoutStopSec=3s \
    --property=LimitCORE=0 /usr/bin/lxc-attach -n android --clear-env --uid=1000 --gid=1000 -- \
    /system/bin/env "MARBLE_VIBRATOR_DEVICE=$event" "LD_LIBRARY_PATH=$inside" "$inside/marble-android-vibrator"
for _ in $(seq 1 8); do
    systemctl is-active --quiet "$unit"
    if android /system/bin/service check "$endpoint" | grep -Fq ': found'; then break; fi
    sleep 1
done
android /system/bin/service check "$endpoint" | grep -F ': found'
pid=$(pidof marble-android-vibrator)
[ "$(stat -Lc '%d:%i' "/proc/$pid/exe")" = "$(stat -c '%d:%i' "$stage/marble-android-vibrator")" ]
[ "$(readlink "/proc/$pid/ns/net")" = "$(readlink "/proc/$guest/ns/net")" ]
grep -Eq '^Uid:[[:space:]]+1000[[:space:]]+1000[[:space:]]+1000[[:space:]]+1000$' "/proc/$pid/status"
android /system/bin/service call "$endpoint" 1 | grep 'Result: Parcel(00000000'

prepare_ngfd()
{
    chmod 0755 "$PWD"
    ngfd=$PWD/ngfd
    install -d -m 0755 "$ngfd" "$ngfd/lib" "$ngfd/plugins.d"
    ln -s /usr/share/ngfd/events.d "$ngfd/events.d"
    grep -Fxq 'plugins-optional = ffmemless;droid-vibrator;devicelock' /usr/share/ngfd/ngfd.ini
    sed 's/^plugins-optional = ffmemless;/plugins-optional = /' /usr/share/ngfd/ngfd.ini > "$ngfd/ngfd.ini"
    chmod 0644 "$ngfd/ngfd.ini"
    for ini in /usr/share/ngfd/plugins.d/*.ini; do
        [ "${ini##*/}" = 50-droid-vibrator.ini ] || ln -s "$ini" "$ngfd/plugins.d/"
    done
    for so in /usr/lib64/ngf/libngfd_*.so; do
        [ "${so##*/}" = libngfd_droid-vibrator.so ] || ln -s "$so" "$ngfd/lib/"
    done
    install -m 0644 ./50-droid-vibrator.ini "$ngfd/plugins.d/"
    install -m 0644 ./libngfd_droid-vibrator.so "$ngfd/lib/"
}

if [ "$mode" = --serve ]; then
    prepare_ngfd
    (
        umask 022
        printf 'NGF_CONF_PATH=%s\nNGF_PLUGIN_PATH=%s/lib\n' "$ngfd" "$ngfd" > ngfd.env
    )
    printf 'marble_halium_vibrator_service=ready|boot_id=%s|instance=vibratorfeature\n' "$boot"
    systemd-notify --pid="$$" --ready
    while systemctl is-active --quiet "$unit"; do sleep 2; done
    exit 1
fi

android /system/bin/service call "$endpoint" 3 i32 0 null | grep 'Result: Parcel(fffffffd'
if [ "$mode" = --ngfd ]; then
    [ -x ./probe-ngfd-haptics ]
    as_owner systemctl --user is-active --quiet ngfd.service
    prepare_ngfd
    install -d -m 0755 "$ngfd/user"
    override=/run/systemd/user/ngfd.service.d/97-marble-vibrator-test.conf
    install -d -m 0755 "${override%/*}"
    [ ! -e "$override" ] && [ ! -L "$override" ]
    (
        umask 022
        set -C
        printf '[Service]\nEnvironment=NGF_CONF_PATH=%s NGF_USER_CONF_PATH=%s/user NGF_PLUGIN_PATH=%s/lib\n' \
            "$ngfd" "$ngfd" "$ngfd" > "$override"
    )
    ngfd_dropin=$override
    as_owner systemctl --user daemon-reload
    as_owner systemctl --user restart ngfd.service
    for _ in $(seq 1 6); do
        ngfd_pid=$(as_owner systemctl --user show -p MainPID --value ngfd.service)
        if [ "$ngfd_pid" -gt 1 ] &&
            grep -Fq "$ngfd/lib/libngfd_droid-vibrator.so" "/proc/$ngfd_pid/maps" 2>/dev/null &&
            dbus-send --system --print-reply --reply-timeout=1200 --dest=org.freedesktop.DBus \
                /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner string:com.nokia.NonGraphicFeedback1.Backend |
                grep -q 'boolean true'; then break; fi
        sleep 1
    done
    if [ "$ngfd_pid" -le 1 ]; then
        journalctl --no-pager --boot -o cat _SYSTEMD_USER_UNIT=ngfd.service -n 22
        exit 1
    fi
    grep -Fq "$ngfd/lib/libngfd_droid-vibrator.so" "/proc/$ngfd_pid/maps"
    if grep -Fq libngfd_ffmemless.so "/proc/$ngfd_pid/maps"; then exit 1; fi
fi

tracefs=/sys/kernel/tracing
if [ ! -d "$tracefs/instances" ]; then tracefs=/sys/kernel/debug/tracing; fi
if [ ! -d "$tracefs/instances" ]; then
    tracefs=$PWD/tracefs
    mkdir "$tracefs"
    mount -t tracefs tracefs "$tracefs"
    trace_mount=$tracefs
fi
trace=$tracefs/instances/marble-haptics-${stage##*.}
mkdir "$trace"
printf '%s\n' haptics_playback haptics_play_work haptics_stop_work > "$trace/set_ftrace_filter"
printf 'function\n' > "$trace/current_tracer"
printf '1\n' > "$trace/tracing_on"
if [ "$mode" = --ngfd ]; then
    as_owner "$PWD/probe-ngfd-haptics" feedback_press
    min_ms=12
    max_ms=70
else
    android /system/bin/service call "$endpoint" 3 i32 120 null | grep 'Result: Parcel(00000000'
    min_ms=85
    max_ms=250
fi
sleep 0.5
printf '0\n' > "$trace/tracing_on"
android /system/bin/service call "$endpoint" 2 | grep 'Result: Parcel(00000000'
awk -v min="$min_ms" -v max="$max_ms" '
    /: haptics_play_work / && match($0, /[0-9]+\.[0-9]+: /) { start=substr($0,RSTART,RLENGTH)+0 }
    /: haptics_stop_work / && start && match($0, /[0-9]+\.[0-9]+: /) {
        duration=(substr($0,RSTART,RLENGTH)+0-start)*1000
        printf "marble_halium_vibrator_motor_ms=%.2f\n", duration
        ready=(duration >= min && duration <= max)
    }
    END { exit !ready }
' "$trace/trace"
printf 'marble_halium_vibrator=ready|boot_id=%s|interface=android-aidl-v1|instance=vibratorfeature|caller=%s\n' \
    "$boot" "${mode#--}"
