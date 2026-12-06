#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
pa_pid=
cleanup() {
    status=$?
    trap - 0
    if [ "$status" -ne 0 ]; then
        grep -E '^[WE]:|alsa-card|udev-detect|Marble jack|UCM|(sink|source).c: Created' /run/audio-test/pulse.log | tail -150 || :
        cat /run/audio-test/cards 2>/dev/null || :
        tail -200 /run/audio-test/pulse.log 2>/dev/null || :
        tail -100 /run/audio-test/pal.log 2>/dev/null || :
        printf 'MARBLE_AUDIO_WIRED_QEMU_FAIL status=%s\n' "$status"
    fi
    if [ -n "$pa_pid" ]; then kill "$pa_pid" 2>/dev/null || :; fi
    sync
    systemctl --force --force poweroff
}
trap cleanup 0

mount -t proc proc /proc
mount -t sysfs sys /sys
mount -t tmpfs tmpfs /run
mkdir -p /run/dbus /run/audio-test /run/user/100000 /dev/shm
mount -t tmpfs tmpfs /dev/shm
chown 100000:100000 /run/audio-test /run/user/100000
chmod 0700 /run/user/100000
export XDG_RUNTIME_DIR=/run/user/100000
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/bus
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
export MARBLE_PAL_TRACE=/run/audio-test/pal.log
export MARBLE_PULSE_PEER=unix:path=/run/user/100000/pulse/dbus-socket
as_user() { runuser -u defaultuser -- "$@"; }

cat /etc/sailfish-release
uname -r
rpm -q pulseaudio alsa-lib pulseaudio-modules-nemo-mainvolume
as_user id
bundle=/test/release
installer=$bundle/install-audio-wired-v1.sh
(cd / && while read -r path; do
    if [ -f "$path" ]; then sha256sum "$path"; fi
done < "$bundle/FILES") > /run/audio-test/baseline
"$installer" --dry-run
"$installer" --apply
busybox ash "$installer" --apply
for path in usr/lib64/alsa-lib/libasound_module_pcm_marble_pal.so \
            usr/lib64/pulse-17.0/modules/module-marble-voicecall.so; do
    /lib/ld-linux-aarch64.so.1 --library-path /usr/lib64/marble-audioreach --list "/$path" |
        grep -F 'libpal.so => /usr/lib64/marble-audioreach/libpal.so'
done

dbus-uuidgen >/etc/machine-id
dbus-daemon --system --fork
as_user dbus-daemon --session --address="$DBUS_SESSION_BUS_ADDRESS" --fork
/usr/lib/systemd/systemd-udevd --daemon
insmod /test/card-fixture.ko
udevadm trigger --subsystem-match=sound --sysname-match=card0 --action=change
udevadm settle --timeout=10
cat /proc/asound/cards
udevadm info --query=property --path=/sys/class/sound/card0
ls -l /dev/snd
export LD_LIBRARY_PATH=/test/mock:/usr/lib64/marble-audioreach

await() {
    tries=0
    until "$@"; do
        tries=$((tries + 1))
        if [ "$tries" -ge 80 ]; then
            printf 'Timeout waiting for %s\n' "$*" >&2
            return 1
        fi
        sleep 0.1
    done
}

pulse_ready() { as_user pactl info >/dev/null 2>&1; }
pulse_start() {
    as_user pulseaudio --daemonize=no -nF /etc/pulse/marble-voicecall.pa \
        --log-level=debug --log-target=stderr --exit-idle-time=-1 --use-pid-file=yes \
        >> /run/audio-test/pulse.log 2>&1 &
    pa_pid=$!
    await pulse_ready
    daemon_pid=$(cat "$XDG_RUNTIME_DIR/pulse/pid")
    as_user pactl list short modules | grep module-alsa-card | grep 'module-udev-detect.discovered=1'
    as_user pactl list short modules | grep -E '(module-marble-voicecall|module-switch-on-port-available)'
}
pulse_stop() {
    as_user pactl exit
    wait "$pa_pid"
    pa_pid=
}
card_state() {
    as_user pactl list cards > /run/audio-test/cards &&
        grep -F '[Out] Speaker:' /run/audio-test/cards >/dev/null &&
        grep -F '[In] Mic:' /run/audio-test/cards >/dev/null &&
        grep -F '[Out] Headphones:' /run/audio-test/cards | grep -F ", $1)" >/dev/null &&
        grep -F '[In] HeadsetMic:' /run/audio-test/cards | grep -F ", $2)" >/dev/null
}
port_state() {
    as_user pactl list sinks | grep -F "Active Port: [Out] $1" >/dev/null &&
        as_user pactl list sources | grep -F "Active Port: [In] $2" >/dev/null
}
state() {
    await card_state "$1" "$2"
    await port_state "$3" "$4"
    grep -E 'Active Profile:|\[(In|Out)\] (Speaker|Headphones|Mic|HeadsetMic):' /run/audio-test/cards
    printf 'PASS availability %s/%s route %s/%s\n' "$1" "$2" "$3" "$4"
}
start_jack() {
    mkfifo "$1"
    /test/jack-fixture "$1" "$2" "$3" >> /run/audio-test/uinput.log &
    jack_pid=$!
    await grep -q "UINPUT_READY $3 state=$2" /run/audio-test/uinput.log
    udevadm settle --timeout=10
}
play_seen() { grep 'MEDIA_WRITE' "$MARBLE_PAL_TRACE" | grep -q "route=$1$"; }
capture_seen() { grep 'MEDIA_READ' "$MARBLE_PAL_TRACE" | grep -q "route=$1$"; }
current_streams() {
    as_user pactl list short sink-inputs | awk '{print $1}'
    as_user pactl list short source-outputs | awk '{print $1}'
}
jack_fds() {
    ls -l "/proc/$daemon_pid/fd" | awk '/ -> \/dev\/input\/event[0-9]+$/ { count++ } END { print count+0 }'
}

start_jack /run/wrong-caps 2 wrong-caps
start_jack /run/wrong-name 2 wrong-name
pulse_start
state 'not available' 'not available' Speaker Mic
as_user pacat --playback --raw --format=s16le --rate=48000 --channels=2 --latency-msec=80 \
    < /dev/zero >/run/audio-test/play.log 2>&1 &
as_user pacat --record --raw --format=s16le --rate=48000 --channels=2 --latency-msec=80 \
    >/dev/null 2>/run/audio-test/record.log &
await play_seen speaker
await capture_seen handset_mic
streams=$(current_streams)
test "$(printf '%s\n' "$streams" | wc -l)" = 2

start_jack /run/jack-command 0 genuine
event=$(grep -l -x 'ukee-mtp-snd-card Headset Jack' /sys/class/input/event*/device/name |
    while read -r name; do
        [ "$(cat "${name%/name}/capabilities/sw")" = d4 ] || continue
        node=${name%/device/name}
        printf '/dev/input/%s\n' "${node##*/}"
    done)
test "$(stat -c '%a %U:%G' "$event")" = '440 root:audio'
as_user test -r "$event"
as_user test ! -w "$event"
printf 'PASS scoped evdev access %s %s\n' "$event" "$(stat -c '%a %U:%G' "$event")"
printf '1\n' > /run/jack-command
state available 'not available' Headphones Mic
test "$(jack_fds)" -eq 1
await play_seen headphones
printf '2\n' > /run/jack-command
state available available Headphones HeadsetMic
await capture_seen headset_mic
test "$(current_streams)" = "$streams"
printf '%s\n' 'PASS active playback and recording survive both PCM changes'

/test/verify-voicecall --wired
state available available Headphones HeadsetMic
# Fresh data must still be reaching the selected media backend after hangup.
after=$(wc -l < "$MARBLE_PAL_TRACE")
sleep 0.4
tail -n "+$((after + 1))" "$MARBLE_PAL_TRACE" | grep -E 'MEDIA_WRITE .*voice=0 route=headphones'
printf '0\n' > /run/jack-command
state 'not available' 'not available' Speaker Mic
test "$(current_streams)" = "$streams"
test "$(cat "$XDG_RUNTIME_DIR/pulse/pid")" = "$daemon_pid"
printf '1\n' > /run/jack-command
state available 'not available' Headphones Mic
printf '9\n' > /run/jack-command
wait "$jack_pid"
state 'not available' 'not available' Speaker Mic
test "$(jack_fds)" -eq 0
printf '%s\n' 'PASS evdev removal closes the jack FD and restores built-in ports'
pulse_stop
grep -x "PAL_CLEAN pid=$daemon_pid" "$MARBLE_PAL_TRACE"
mv /run/audio-test/pulse.log /run/audio-test/pulse-first.log

start_jack /run/new-jack 2 genuine
pulse_start
state available available Headphones HeadsetMic
# The daemon chose the boot profile before publishing the first native endpoints.
grep 'Marble jack: TRRS' /run/audio-test/pulse.log
grep -E 'sink\.c: Created .*Headphones' /run/audio-test/pulse.log
grep -E 'source\.c: Created .*HeadsetMic' /run/audio-test/pulse.log
if grep -Eq '(sink|source)\.c: Created .*(Speaker|__Mic__)' /run/audio-test/pulse.log; then
    exit 1
fi
printf '%s\n' 'PASS startup EVIOCGSW detects an already inserted TRRS'

# Model an external output explicitly selected by Bluetooth policy or the user.
# Test cross-card default routing independently of any guest Bluetooth hardware.
external=$(as_user pactl load-module module-null-sink sink_name=bt_fixture sink_properties=device.bus=bluetooth)
as_user pactl set-default-sink bt_fixture
printf '0\n' > /run/new-jack
state 'not available' 'not available' Speaker Mic
test "$(as_user pactl get-default-sink)" = bt_fixture
printf '2\n' > /run/new-jack
state available available Headphones HeadsetMic
test "$(as_user pactl get-default-sink)" = bt_fixture
as_user pactl unload-module "$external"
printf '%s\n' 'PASS wired state did not replace the selected external default output'

# Inspect the optional Sailfish policy path using the release module and OHM
# rules as-is. The Marble startup configuration delegates to the stock PA
# switch module and must pass the wired matrix independently.
/usr/sbin/ohmd --no-daemon --mlock=none >/run/audio-test/ohm.log 2>&1 &
ohm_pid=$!
sleep 1
if policy=$(as_user pactl load-module module-policy-enforcement 2>/run/audio-test/policy-load.log); then
    printf '%s\n' 'POLICY module-policy-enforcement loaded with distribution defaults'
    printf '0\n' > /run/new-jack
    state 'not available' 'not available' Speaker Mic
    printf '2\n' > /run/new-jack
    state available available Headphones HeadsetMic
    as_user pactl unload-module "$policy"
else
    printf '%s\n' 'POLICY module-policy-enforcement initialization failed with distribution defaults'
    cat /run/audio-test/policy-load.log
    grep -E 'policy-enforcement|xpolicy' /run/audio-test/pulse.log | tail -25
fi
if kill -0 "$ohm_pid" 2>/dev/null; then
    printf '%s\n' 'POLICY OHM process is running'
    kill "$ohm_pid"
fi
tail -20 /run/audio-test/ohm.log
pulse_stop
grep -x "PAL_CLEAN pid=$daemon_pid" "$MARBLE_PAL_TRACE"
grep -E 'module-switch-on-port-available.c: (Trying|Switching initial)' /run/audio-test/pulse-first.log | head -30
if grep -h -E '(failed to (open|start) PAL|Marble voice: PAL .*failed|Marble jack: could not|ALSA woke us up)' \
        /run/audio-test/pulse-first.log /run/audio-test/pulse.log; then
    exit 1
fi
cat "$MARBLE_PAL_TRACE"
busybox ash "$installer" --rollback
"$installer" --rollback
(cd / && sha256sum -c /run/audio-test/baseline)
test ! -e /etc/udev/rules.d/96-marble-jack.rules
test ! -e /etc/pulse/x-maemo-match.table || grep -q 'etc/pulse/x-maemo-match.table' /run/audio-test/baseline
printf '%s\n' 'PASS two applies and two rollbacks restore baseline' MARBLE_AUDIO_WIRED_QEMU_PASS
