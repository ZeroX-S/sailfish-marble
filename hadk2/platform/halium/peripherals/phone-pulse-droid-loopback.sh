#!/bin/sh
set -eu

stage=$1
boot=$2
mode=${3:-private}
bb=/marble-net/.watchdog/busybox
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(id -u defaultuser)" = 100000 ]
[ "$(findmnt -nr -o FSTYPE --target "$stage")" = tmpfs ]
runtime=$stage/runtime
client_runtime=$runtime
unit=
record=
sampler=

cleanup()
{
    result=$?
    trap - EXIT HUP INT TERM
    for process in "$record" "$sampler"; do
        [ -n "$process" ] || continue
        kill -TERM "$process" 2>/dev/null || :
        wait "$process" 2>/dev/null || :
    done
    if [ "$result" != 0 ] && [ -n "$unit" ]; then
        journalctl -b -u "$unit" --no-pager -o cat |
            grep -Ei 'error|fail|droid|android|libhybris|alsa|Loading' | tail -50 || :
    fi
    if [ -n "$unit" ] && [ "$(systemctl show -p LoadState --value "$unit")" != not-found ]; then
        "$bb" timeout -k 1 10 systemctl stop "$unit" || result=1
    fi
    printf 'marble_halium_pulse_cleanup|result=%s\n' "$result"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

install -d -m 0700 -o 100000 -g "$(id -g defaultuser)" "$runtime"
if [ "$mode" = installed ]; then
    client_runtime=/run/user/100000
    pulse=$client_runtime/pulse/native
    modules=/usr/lib64/pulse-17.0/modules
else
    [ "$mode" = private ]
    pulse=$runtime/native
    modules=$stage/modules
    unit=marble-pulse-droid-${stage##*.}.service
    printf '%s\n' \
        "load-module module-native-protocol-unix socket=$pulse" \
        "load-module module-droid-card module_id=usb config=$stage/audio-policy.xml" \
        'load-module module-suspend-on-idle timeout=5' > "$stage/pulse.pa"
    chmod 0644 "$stage/pulse.pa"
    systemd-run --no-block --collect --unit="$unit" --uid=defaultuser --property=SupplementaryGroups=audio \
        --property=RuntimeMaxSec=100 \
        --setenv="XDG_RUNTIME_DIR=$runtime" \
        --setenv="PULSE_STATE_PATH=$runtime" --setenv="PULSE_RUNTIME_PATH=$runtime" \
        --setenv="LD_LIBRARY_PATH=$modules" \
        /usr/bin/pulseaudio -n --daemonize=no --fail=yes --use-pid-file=no --exit-idle-time=-1 --log-level=debug \
        --dl-search-path="$modules:/usr/lib64/pulse-17.0/modules" --file="$stage/pulse.pa"
fi

client()
{
    runuser -u defaultuser -- env "XDG_RUNTIME_DIR=$client_runtime" "PULSE_SERVER=unix:$pulse" "$@"
}
for _ in $(seq 1 15); do
    if [ -S "$pulse" ] && client /usr/bin/pactl list short cards 2>/dev/null | grep -Fq 'droid_card.usb'; then break; fi
    sleep 1
done
client /usr/bin/pactl list short cards | grep -F 'droid_card.usb'
if [ "$mode" = installed ]; then
    pid=$(client env "DBUS_SESSION_BUS_ADDRESS=unix:path=$client_runtime/dbus/user_bus_socket" \
        systemctl --user show -p MainPID --value pulseaudio.service)
else
    pid=$(systemctl show -p MainPID --value "$unit")
fi
[ "$pid" -gt 1 ] && grep -Fq "$modules/module-droid-card.so" "/proc/$pid/maps"
grep -Fq '/vendor/lib64/hw/audio.usb.default.so' "/proc/$pid/maps"
sink=sink.Marble_Playback
source=source.Marble_Primary_Capture
client pactl list short sinks | awk -v want="$sink" '$2 == want {ok=1} END {exit !ok}'
client pactl list short sources | awk -v want="$source" '$2 == want {ok=1} END {exit !ok}'
if [ "$mode" = installed ]; then
    [ "$(client pactl get-default-sink)" = "$sink" ] && [ "$(client pactl get-default-source)" = "$source" ]
fi
printf 'marble_halium_pulse_route=ready|module=usb|sink=%s|source=%s\n' "$sink" "$source"

pcm()
{
    for pcm_node in pcm0p pcm2c; do
        printf 'marble_halium_pulse_pcm|phase=%s|node=%s|snapshot=%s\n' "$1" "$pcm_node" "$2"
        awk '/^state:|^hw_ptr[[:space:]]*:/' "/proc/asound/card0/$pcm_node/sub0/status"
        awk '/^(format|channels|rate):/' "/proc/asound/card0/$pcm_node/sub0/hw_params"
    done
}
for sample in silence tone; do
    (
        client "$bb" timeout -k 1 6 /usr/bin/pacat --record --raw --format=s16le --rate=48000 \
            --channels=2 --device="$source" 2>"$runtime/$sample-record.log" |
            "$bb" dd iflag=fullblock bs=192000 count=3 2>/dev/null
    ) > "$runtime/$sample.capture" &
    record=$!
    (sleep 1.5; pcm "$sample" 1; sleep 0.55; pcm "$sample" 2) > "$runtime/$sample-pcm.log" &
    sampler=$!
    sleep 0.65
    client "$bb" timeout -k 1 8 /usr/bin/pacat --playback --raw --format=s16le --rate=48000 \
        --channels=2 --device="$sink" < "$stage/pulse-test-$sample.raw"
    wait "$record"
    record=
    wait "$sampler"
    sampler=
    cat "$runtime/$sample-pcm.log"
    bytes=$(stat -c %s "$runtime/$sample.capture")
    printf 'marble_halium_pulse_sample|phase=%s|captured_bytes=%s\n' "$sample" "$bytes"
    if [ "$bytes" != 576000 ]; then
        tail -15 "$runtime/$sample-record.log"
        exit 1
    fi
    for pcm_node in pcm0p pcm2c; do
        if ! awk -v node="$pcm_node" '
            /^marble_halium_pulse_pcm/ {selected=(index($0, "|node=" node "|") > 0); next}
            selected && /^state: RUNNING$/ {running++}
            selected && /^hw_ptr[[:space:]]*:/ {pointer[++n]=$NF}
            selected && /^format: S16_LE$/ {format++}
            selected && /^channels: 2$/ {channels++}
            selected && /^rate: 48000( \(48000\/1\))?$/ {rate++}
            END {
                exit !(running==2 && format==2 && channels==2 && rate==2 && n==2 && pointer[2]>pointer[1])
            }
        ' "$runtime/$sample-pcm.log"; then
            printf 'marble_halium_pulse=blocked|phase=%s|reason=no-hardware-advance|pcm=%s\n' "$sample" "$pcm_node"
            exit 1
        fi
    done
done
if ! "$stage/analyze" "$runtime/silence.capture" "$runtime/tone.capture"; then
    printf '%s\n' 'marble_halium_pulse=blocked|reason=no-acoustic-return'
    exit 1
fi
printf '%s\n' 'marble_halium_pulse=ready|module=usb|scope=defaultuser-pulse-physical-speaker-mic'
