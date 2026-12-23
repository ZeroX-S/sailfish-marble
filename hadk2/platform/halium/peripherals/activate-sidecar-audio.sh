#!/bin/sh
set -eu
umask 077

policy=/usr/share/marble-halium/audio/audio-policy.xml
state=${XDG_RUNTIME_DIR:?}/marble-halium-audio-route
sink=sink.Marble_Playback
source=source.Marble_Primary_Capture
export PULSE_SERVER=unix:$XDG_RUNTIME_DIR/pulse/native

module_exists()
{
    pactl list short modules 2>/dev/null |
        awk -F '\t' -v id="$1" -v conf="$policy" '
            $1 == id && $2 == "module-droid-card" && index($3, "module_id=usb config=" conf) == 1 {ok=1}
            END {exit !ok}
        '
}

if [ "${1:-}" = stop ]; then
    if [ -s "$state/module" ]; then
        read -r module < "$state/module"
        if module_exists "$module"; then
            current_sink=$(pactl get-default-sink || :)
            current_source=$(pactl get-default-source || :)
            previous_sink=$(cat "$state/previous-sink")
            previous_source=$(cat "$state/previous-source")
            pactl unload-module "$module"
            if [ "$current_sink" = "$sink" ] && [ -n "$previous_sink" ]; then
                pactl set-default-sink "$previous_sink" || :
            fi
            if [ "$current_source" = "$source" ] && [ -n "$previous_source" ]; then
                pactl set-default-source "$previous_source" || :
            fi
        fi
    fi
    for file in module previous-sink previous-source; do
        if [ -f "$state/$file" ]; then unlink "$state/$file"; fi
    done
    if [ -d "$state" ]; then rmdir "$state"; fi
    exit 0
fi
[ "$#" = 0 ]
[ "$(id -u)" = 100000 ]
[ "$(cat /run/marble-halium-audio/boot-id)" = "$(cat /proc/sys/kernel/random/boot_id)" ]
[ -S "$XDG_RUNTIME_DIR/pulse/native" ]
mkdir -p "$state"
if [ -s "$state/module" ]; then
    read -r module < "$state/module"
    if module_exists "$module"; then exit 0; fi
fi
previous_sink=$(pactl get-default-sink || :)
previous_source=$(pactl get-default-source || :)
module=$(pactl load-module module-droid-card module_id=usb "config=$policy")
case "$module" in ''|*[!0-9]*) exit 1 ;; esac
rollback()
{
    result=$?
    trap - EXIT HUP INT TERM
    if [ "$result" != 0 ]; then
        pactl unload-module "$module" || :
        if [ -n "$previous_sink" ]; then pactl set-default-sink "$previous_sink" || :; fi
        if [ -n "$previous_source" ]; then pactl set-default-source "$previous_source" || :; fi
    fi
    exit "$result"
}
trap rollback EXIT
trap 'exit 1' HUP INT TERM
pactl list short sinks | awk -v want="$sink" '$2 == want {ok=1} END {exit !ok}'
pactl list short sources | awk -v want="$source" '$2 == want {ok=1} END {exit !ok}'
pactl set-default-sink "$sink"
pactl set-default-source "$source"
printf '%s\n' "$previous_sink" > "$state/previous-sink"
printf '%s\n' "$previous_source" > "$state/previous-source"
printf '%s\n' "$module" > "$state/module"
printf 'marble_halium_audio_desktop=ready|module=usb|sink=%s|source=%s\n' "$sink" "$source"
