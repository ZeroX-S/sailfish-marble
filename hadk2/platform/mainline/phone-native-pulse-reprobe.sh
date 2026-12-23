#!/bin/sh
# Compare startup with a same-arguments detector reload in an owned stock session.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_pulse_reprobe=blocked|reason=%s\n' "$1" >&2
    exit 1
}

case "${1:-}:$#" in
    --stock-startup:3|--detector-reload:3) arm=${1#--} ;;
    *) printf 'Usage: %s --stock-startup|--detector-reload BOOT_ID R13_AUDIO_PAYLOAD\n' "$0" >&2; exit 2 ;;
esac

[ "$(id -u)" = 0 ] && [ -f /marble-net/session-kept ] || fail expected-root-in-development-session
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
inventory=$(sh "$here/phone-native-wlan-audio.sh" --check) || fail inventory-failed
printf '%s\n' "$inventory" >&2
printf '%s\n' "$inventory" | grep -Eq '^marble_native_audio=alsa-ready\|' || fail audio-not-ready
boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$boot" = "$2" ] || fail unexpected-boot-id
payload=$(CDPATH='' cd -- "$3" && pwd) || fail missing-r13-payload
[ "$(findmnt -nr -o FSTYPE --target "$payload")" = tmpfs ] || fail payload-not-in-ram
(
    cd "$payload"
    sha256sum -c <<'SUMS'
f39e4e330920923709f8d062bfe0cb70d12bc942c3fc8d9dd0f45eea7d265f06  amixer
fec9afb531a8e036eba1d81651896e1b2c1f78b0234dbadc8e7549563f09407b  pulse-test-silence.raw
784915e3f0d847e776d03a690afc155a4c236d314cd830d3489a7f2d651bfbe8  pulse-test-tone.raw
SUMS
) >&2 || fail invalid-r13-payload
[ -x "$payload/amixer" ] || fail amixer-not-executable

config=/etc/pulse/default.pa
config_before=$(sha256sum "$config")
[ "${config_before%% *}" = 96a84be0bfa703879f35e5dc82e9c8beba9fae9e698fc17f6e012dc47d9b0f9c ] ||
    fail unexpected-stock-pulse-config
grep -Fxq 'load-module module-udev-detect' "$config" || fail unexpected-stock-detector-profile
check_card()
{
    awk '
        $1 ~ /^[0-9]+$/ { count++; if ($1 == 0 && /[[:space:]]SM8475-Xiaomi-Marble([[:space:]]|$)/) marble=1 }
        END { exit !(count == 1 && marble) }
    ' /proc/asound/cards || fail expected-sole-native-marble-card-zero
}
check_card
gadget=/config/usb_gadget/marble_witness
control=$(cat "$gadget/functions/ecm.usb0/ifname")
case "$control" in ''|*[!a-zA-Z0-9_.-]*) fail invalid-control-interface ;; esac
check_usb()
{
    if ! { [ "$(cat "$gadget/UDC")" = a600000.usb ] &&
        [ "$(cat /sys/class/udc/a600000.usb/state)" = configured ] &&
        ip -o -4 address show dev "$control" | grep -Eq '[[:space:]]192\.168\.231\.1/30[[:space:]]'; }; then
        fail usb-control-lost
    fi
}
check_usb

busybox=/marble-net/.watchdog/busybox
uid=$(id -u defaultuser)
[ "$uid" = 100000 ] || fail unexpected-seat-uid
runtime=/run/user/$uid
bus=$runtime/dbus/user_bus_socket
pulse_socket=$runtime/pulse/native
home=$(getent passwd defaultuser | cut -d: -f6)
[ -S "$bus" ] && [ "$(findmnt -nr -o FSTYPE --target "$home")" = tmpfs ] || fail missing-ram-user-seat
seat=$(loginctl show-seat seat0 -p ActiveSession --value)
[ -n "$seat" ] && [ "$(loginctl show-session "$seat" -p User --value)" = "$uid" ] ||
    fail unexpected-active-seat
client()
{
    "$busybox" timeout -k 2 10 systemd-run --quiet --wait --pipe --uid=defaultuser \
        --setenv="XDG_RUNTIME_DIR=$runtime" --setenv="DBUS_SESSION_BUS_ADDRESS=unix:path=$bus" \
        --setenv="PULSE_SERVER=unix:$pulse_socket" "$@"
}
userctl() { client /usr/bin/systemctl --user "$@"; }
pa() { client /usr/bin/pactl "$@"; }
state() { userctl show -p ActiveState --value "$1"; }
amixer() { "$busybox" timeout -k 2 3 "$payload/amixer" -c 0 "$@"; }
mixer_get() { amixer cget "$1" | sed -n 's/^  : values=//p'; }
environment=$(userctl show-environment)
if printf '%s\n' "$environment" | grep -q '^ALSA_CONFIG_UCM2='; then fail nonstandard-ucm-environment; fi
client /bin/sh -c '[ -r /dev/snd/controlC0 ] && [ -w /dev/snd/controlC0 ]' ||
    fail user-cannot-access-alsa
[ "$(state pulseaudio.socket)" = inactive ] && [ "$(state pulseaudio.service)" = inactive ] &&
    [ "$(userctl show -p ExecMainStartTimestampMonotonic --value pulseaudio.service)" = 0 ] ||
    fail expected-first-pulse-start-of-seat
[ "$(mixer_get 'iface=CARD,name=Headphone Jack')" = off ] || fail headphones-present-or-jack-unknown

# Reserve one audio arm per boot once the mutation is about to start.
work=/run/marble-native-pulse-reprobe
mkdir "$work" || fail audio-arm-already-attempted-this-boot
printf '%s\n' "$arm" > "$work/arm"
mixer=$work/mixer.tsv
owned=no
cleanup()
{
    result=$?
    restore=0
    if [ "$owned" = yes ]; then
        userctl stop pulseaudio.socket >&2 || restore=1
        userctl stop pulseaudio.service >&2 || restore=1
        [ "$(state pulseaudio.socket)" = inactive ] && [ "$(state pulseaudio.service)" = inactive ] || restore=1
        while IFS="$(printf '\t')" read -r control_name saved; do
            if [ "$(mixer_get "name=$control_name")" != "$saved" ]; then
                amixer -q cset "name=$control_name" "$saved" >&2 || restore=1
            fi
            [ "$(mixer_get "name=$control_name")" = "$saved" ] || restore=1
        done < "$mixer"
    fi
    if [ "$restore" = 0 ]; then rm -f -- "$mixer" || restore=1; fi
    [ "$(sha256sum "$config")" = "$config_before" ] || restore=1
    printf 'marble_pulse_reprobe_restore|run_exit=%s|restore_exit=%s\n' "$result" "$restore" >&2
    if [ "$result" = 0 ]; then result=$restore; fi
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
for control_name in 'TERTIARY_TDM_RX_0 Audio Mixer MultiMedia1' 'MultiMedia3 Mixer TX_CODEC_DMA_TX_3' \
    'Speaker Top Profile Set' 'Speaker Bottom Profile Set' 'Speaker Top PCM Playback Volume' \
    'Speaker Bottom PCM Playback Volume' 'TX DEC0 MUX' 'TX SMIC MUX0' 'TX_AIF1_CAP Mixer DEC0' \
    'DEC0 MODE' 'TX_DEC0 Volume' 'ADC1_MIXER Switch' 'ADC1 Switch' 'ADC1 Volume' 'TX0 MODE'; do
    original=$(mixer_get "name=$control_name")
    [ -n "$original" ] || fail missing-marble-mixer-control
    printf '%s\t%s\n' "$control_name" "$original" >> "$mixer"
done
printf 'marble_pulse_reprobe_arm=%s|boot_id=%s|stock_config=%s\n' "$arm" "$boot" "${config_before%% *}" >&2
printf 'marble_pulse_reprobe_kernel=%s\n' "$(uname -v)" >&2

owned=yes
userctl start pulseaudio.socket >&2
server=$(pa info)
printf '%s\n' "$server" | grep -Fxq 'Server Version: 17.0' || fail unexpected-pulseaudio-version
pid=$(userctl show -p MainPID --value pulseaudio.service)
case "$pid" in ''|0|*[!0-9]*) fail invalid-pulse-pid ;; esac
[ "$(readlink -f "/proc/$pid/exe")" = /usr/bin/pulseaudio ] || fail unexpected-pulse-executable
awk -v uid="$uid" -v gid="$(getent group audio | cut -d: -f3)" '
    /^Uid:/ { user=($2 == uid) }
    /^Groups:/ { for (i=2; i<=NF; i++) if ($i == gid) audio=1 }
    END { exit !(user && audio) }
' "/proc/$pid/status" || fail pulse-user-missing-audio-group

idle()
{
    playback_streams=$(pa list short sink-inputs)
    capture_streams=$(pa list short source-outputs)
    [ -z "$playback_streams" ] && [ -z "$capture_streams" ] || fail competing-stream
}

lookup_modules()
{
    modules=$(pa list short modules)
    detector=$(printf '%s\n' "$modules" | awk -F '\t' '$2 == "module-udev-detect" {print $1}')
    detector_args=$(printf '%s\n' "$modules" | awk -F '\t' '$2 == "module-udev-detect" {print $3}')
    card=$(printf '%s\n' "$modules" | awk -F '\t' '$2 == "module-alsa-card" {print $1}')
    card_args=$(printf '%s\n' "$modules" | awk -F '\t' '$2 == "module-alsa-card" {print $3}')
    case "$detector" in ''|*[!0-9]*) fail expected-one-detector-module ;; esac
    case "$card" in ''|*[!0-9]*) fail expected-one-alsa-card-module ;; esac
    [ -z "$detector_args" ] || fail unexpected-detector-arguments
    printf '%s\n' "$card_args" | awk '
        {
            for (i=1; i<=NF; i++) {
                if ($i ~ /^tsched=/) { tsched++; scheduled=($i == "tsched=yes") }
                if ($i == "use_ucm=yes") ucm=1
                if ($i == "device_id=\"0\"") device=1
                if ($i == "card_name=\"alsa_card.platform-sound\"") marble=1
            }
        }
        END { exit !(tsched == 1 && scheduled && ucm && device && marble) }
    ' || fail stock-card-arguments-mismatch
}

idle
lookup_modules
card_before=$card
args_before=$card_args
printf 'marble_pulse_reprobe_card_before|id=%s|args=%s\n' "$card_before" "$args_before" >&2
uptime_seconds() { cut -d. -f1 /proc/uptime; }
due=$(( $(uptime_seconds) + 8 ))
if [ "$arm" = detector-reload ]; then
    check_usb
    check_card
    pa unload-module "$detector" >&2
    modules=$(pa list short modules)
    if printf '%s\n' "$modules" | awk -F '\t' -v id="$card" '$1 == id && $2 == "module-alsa-card" {found=1} END {exit !found}'; then
        pa unload-module "$card" >&2
    fi
    pa load-module module-udev-detect >&2
fi
[ "$(uptime_seconds)" -lt "$due" ] || fail reload-missed-common-settle-point
while [ "$(uptime_seconds)" -lt "$due" ]; do sleep 0.2; done
lookup_modules
[ "$card_args" = "$args_before" ] || fail card-arguments-changed
[ "$(userctl show -p MainPID --value pulseaudio.service)" = "$pid" ] || fail pulse-daemon-changed
case "$arm" in
    stock-startup) [ "$card" = "$card_before" ] || fail unexpected-card-reload ;;
    detector-reload) [ "$card" != "$card_before" ] || fail expected-new-card-module ;;
esac
printf 'marble_pulse_reprobe_card_after|id=%s|args=%s\n' "$card" "$card_args" >&2

sink=alsa_output.platform-sound.HiFi__Speaker__sink
source=alsa_input.platform-sound.HiFi__Mic__source
pa list cards | grep -Eq '^[[:space:]]*Active Profile:[[:space:]]*HiFi$' || fail unexpected-alsa-profile
verify_route()
{
    route=$(pa list "$1" | awk -v expected="$2" '
        $1 == "Name:" { found=($2 == expected) }
        found && ($1 == "Mute:" || $1 == "Volume:" || /^[[:space:]]*Active Port:/) {
            sub(/^[[:space:]]*/, ""); print
        }
    ')
    if ! { printf '%s\n' "$route" | grep -Fxq "Active Port: $3" &&
        printf '%s\n' "$route" | grep -Fxq 'Mute: no' &&
        printf '%s\n' "$route" | grep -q '^Volume: '; }; then
        fail inactive-or-muted-route
    fi
    printf 'marble_pulse_reprobe_route=%s|%s\n' "$2" "$(printf '%s\n' "$route" | tr '\n' '|')" >&2
}
verify_route sinks "$sink" '[Out] Speaker'
verify_route sources "$source" '[In] Mic'

pcm()
{
    for node in /proc/asound/card0/pcm0p/sub0 /proc/asound/card0/pcm2c/sub0; do
        printf 'marble_pulse_reprobe_pcm=%s|node=%s|snapshot=%s\n' "$1" "$node" "$2"
        awk '/^state:|^hw_ptr|^appl_ptr/' "$node/status"
        awk '/^(format|channels|rate|period_size|buffer_size):/' "$node/hw_params"
    done
}
for phase in silence tone; do
    idle
    check_usb
    (
        client "$busybox" timeout -s TERM 5 /usr/bin/pacat --record --raw --format=s16le --rate=48000 \
            --channels=2 --device="$source" | "$busybox" dd iflag=fullblock bs=192000 count=3 2>/dev/null
    ) &
    record=$!
    (sleep 1.6; pcm "$phase" 1; sleep 0.6; pcm "$phase" 2) >&2 &
    sampler=$!
    sleep 1
    playback=0
    client "$busybox" timeout -k 2 7 /usr/bin/pacat --playback --raw --format=s16le --rate=48000 \
        --channels=2 --device="$sink" < "$payload/pulse-test-$phase.raw" >&2 || playback=$?
    capture=0
    wait "$record" || capture=$?
    wait "$sampler"
    printf 'marble_pulse_reprobe_sample=%s|playback_exit=%s|capture_exit=%s\n' "$phase" "$playback" "$capture" >&2
    [ "$playback:$capture" = 0:0 ] || fail pcm-stream-failed
    check_usb
done
