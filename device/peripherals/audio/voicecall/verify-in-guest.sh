#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
cleanup() {
    status=$?
    trap - 0
    if [ "$status" -ne 0 ]; then
        cat /run/marble-verify/pulse.log /run/marble-verify/pal.log 2>/dev/null || :
        printf 'MARBLE_VOICECALL_QEMU_FAIL status=%s\n' "$status"
    fi
    if [ -n "${pa_pid-}" ]; then kill "$pa_pid" 2>/dev/null || :; fi
    sync
    /test/busybox poweroff -f
}
trap cleanup 0

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t tmpfs tmpfs /run
mkdir -p /run/dbus /run/marble-verify /run/user/100000
mkdir -p /dev/shm
mount -t tmpfs tmpfs /dev/shm
dbus-uuidgen >/etc/machine-id
chown 100000:100000 /run/marble-verify /run/user/100000
chmod 0700 /run/user/100000
export XDG_RUNTIME_DIR=/run/user/100000
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/bus
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
export MARBLE_PAL_TRACE=/run/marble-verify/pal.log
export MARBLE_PULSE_PEER=unix:path=/run/user/100000/pulse/dbus-socket

p1_state() {
    sha256sum /etc/pulse/marble.pa /etc/pulse/x-maemo-match.table \
        /usr/lib64/alsa-lib/libasound_module_pcm_marble_pal.so \
        /usr/lib64/marble-audioreach/libpal.so \
        /usr/share/alsa/ucm2/Marble/Marble.conf /usr/share/alsa/ucm2/Marble/HiFi.conf
}

p1_state > /run/marble-verify/p1-before
installer=/test/release/install-voicecall-audio-v1.sh
sh -n "$installer"
/test/busybox ash -n "$installer"
sh "$installer" --dry-run
/test/busybox ash "$installer" --dry-run
test ! -e /etc/pulse/marble-voicecall.pa
sh "$installer" --apply
/test/busybox ash "$installer" --apply
test -f /etc/systemd/user/pulseaudio.service.d/96-marble-voicecall.conf
p1_state | cmp /run/marble-verify/p1-before -
printf '%s\n' 'PASS POSIX sh and BusyBox ash installer dry-run and repeatable apply'

# Use the real P1 loader path before substituting the traced PAL for the call.
/lib/ld-linux-aarch64.so.1 --library-path /usr/lib64/marble-audioreach --list \
    /usr/lib64/pulse-17.0/modules/module-marble-voicecall.so |
    grep -F 'libpal.so => /usr/lib64/marble-audioreach/libpal.so'
printf '%s\n' 'PASS the staged module resolves the native PAL dependency closure'
export LD_LIBRARY_PATH=/test/mock:/usr/lib64/marble-audioreach

as_user() { runuser -u defaultuser -- "$@"; }
dbus-daemon --system --fork
as_user dbus-daemon --session --address="$DBUS_SESSION_BUS_ADDRESS" --fork
as_user pulseaudio --daemonize=no -nF /etc/pulse/marble-voicecall.pa \
    --log-level=info --log-target=stderr --exit-idle-time=-1 >/run/marble-verify/pulse.log 2>&1 &
pa_pid=$!
attempt=0
while ! as_user pactl info >/dev/null 2>&1; do
    kill -0 "$pa_pid"
    attempt=$((attempt + 1))
    test "$attempt" -lt 20
    sleep 1
done
as_user pactl list short modules | grep module-marble-voicecall
as_user pactl load-module module-alsa-sink device=marble_ukee sink_name=marble_verify \
    format=s16le rate=48000 channels=2 tsched=0 mmap=0
as_user pactl list short sinks
as_user pacat --playback --raw --device=marble_verify --format=s16le --rate=48000 --channels=2 \
    --latency-msec=80 </dev/zero >/run/marble-verify/play.log 2>&1 &
play_pid=$!
/test/verify-voicecall
cat /run/marble-verify/pal.log
kill "$play_pid" 2>/dev/null || :
as_user pactl exit
wait "$pa_pid"
pa_pid=
/test/busybox ash "$installer" --rollback
sh "$installer" --rollback
test ! -e /etc/pulse/marble-voicecall.pa
test ! -e /etc/systemd/user/pulseaudio.service.d/96-marble-voicecall.conf
test ! -e /etc/dbus-1/system.d/96-marble-voicecall-dbus.conf
test ! -e /usr/lib64/pulse-17.0/modules/module-marble-voicecall.so
p1_state | cmp /run/marble-verify/p1-before -
printf '%s\n' 'PASS repeatable rollback and P1 file digests' MARBLE_VOICECALL_QEMU_PASS
