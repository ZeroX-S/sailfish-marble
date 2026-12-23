#!/bin/sh
# Check the stock Sailfish feedback event on the installed Android HAL.
set -eu
umask 077
export LC_ALL=C

[ "$#" = 2 ]
boot=$1
probe=$2
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(cat /marble-net/mainline-identity)" = '7b02612010000053 physical marble' ]
[ -s /marble-net/sidecar-root ] && [ -x "$probe" ]
systemctl is-active --quiet marble-halium-vibrator.service
[ "$(systemctl show -p Result --value marble-halium-vibrator.service)" = success ]
rpm -V adaptation-marble-halium-vibrator
as_owner()
{
    runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"
}
pid=$(as_owner systemctl --user show -p MainPID --value ngfd.service)
[ "$pid" -gt 1 ]
grep -Fq ' /run/marble-halium-vibrator/ngfd/lib/libngfd_droid-vibrator.so' "/proc/$pid/maps"
if grep -Fq libngfd_ffmemless.so "/proc/$pid/maps"; then exit 1; fi
lxc-attach -n android -- /system/bin/service check android.hardware.vibrator.IVibrator/vibratorfeature |
    grep -Fx 'Service android.hardware.vibrator.IVibrator/vibratorfeature: found'

tracefs=/sys/kernel/tracing
if [ ! -d "$tracefs/instances" ]; then tracefs=/sys/kernel/debug/tracing; fi
mount_dir=
trace=
cleanup()
{
    result=$?
    trap - EXIT HUP INT TERM
    if [ -n "$trace" ]; then
        printf '0\n' > "$trace/tracing_on" || result=1
        rmdir "$trace" || result=1
    fi
    if [ -n "$mount_dir" ]; then
        umount "$mount_dir" || result=1
        rmdir "$mount_dir" || result=1
    fi
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ ! -d "$tracefs/instances" ]; then
    tracefs=$(mktemp -d /run/marble-vibrator-trace.XXXXXXXX)
    mount -t tracefs tracefs "$tracefs"
    mount_dir=$tracefs
fi
trace=$tracefs/instances/marble-installed-vibrator-$$
mkdir "$trace"
printf '%s\n' haptics_playback haptics_play_work haptics_stop_work > "$trace/set_ftrace_filter"
printf 'function\n' > "$trace/current_tracer"
printf '1\n' > "$trace/tracing_on"
as_owner "$probe" feedback_press
sleep 0.4
printf '0\n' > "$trace/tracing_on"
awk '
    /: haptics_play_work / && match($0, /[0-9]+\.[0-9]+: /) { start=substr($0,RSTART,RLENGTH)+0 }
    /: haptics_stop_work / && start && match($0, /[0-9]+\.[0-9]+: /) {
        duration=(substr($0,RSTART,RLENGTH)+0-start)*1000
        printf "marble_halium_vibrator_motor_ms=%.2f\n", duration
        ready=(duration >= 12 && duration <= 70)
    }
    END { exit !ready }
' "$trace/trace"
printf 'marble_installed_halium_vibrator=ready|boot_id=%s|ngfd_pid=%s|event=feedback_press\n' "$boot" "$pid"
