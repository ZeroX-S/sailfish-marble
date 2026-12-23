#!/bin/sh
# Passive readiness snapshot. Run before stopping the Halium RAM session.
set -eu

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
    printf 'usage: %s EXPECTED_SAILFISH_RELEASE [EXPECTED_BOOT_ID]\n' "$0" >&2
    exit 2
fi
release=$1
boot=$(cat /proc/sys/kernel/random/boot_id)
if ! grep -Fxq 'ID=sailfishos' /etc/sailfish-release ||
   ! grep -Fxq "VERSION_ID=$release" /etc/sailfish-release ||
   [ "$(cat /proc/1/comm)" != systemd ] ||
   { [ "$#" -eq 2 ] && [ "$boot" != "$2" ]; }; then
    printf 'marble_parity_snapshot=blocked|reason=runtime-identity-mismatch\n'
    exit 1
fi
printf 'marble_parity_identity=observed|os=%s|kernel=%s|boot_id=%s|pid1=systemd\n' \
    "$release" "$(uname -r)" "$boot"

record()
{
    printf 'marble_parity_%s\n' "$1"
}

count_nodes()
{
    count=0
    for node do
        if [ -e "$node" ]; then count=$((count + 1)); fi
    done
    printf '%s' "$count"
}

report_nodes()
{
    feature=$1
    shift
    nodes=$(count_nodes "$@")
    outcome=not-observed
    if [ "$nodes" -gt 0 ]; then outcome=observed; fi
    record "$feature=$outcome|scope=device-nodes|count=$nodes"
}

bus_call()
{
    busctl --system --timeout=2s --auto-start=no --no-pager call "$@"
}

names=
units=
if command -v busctl >/dev/null 2>&1; then
    names=$(bus_call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ListNames 2>/dev/null) || names=
    units=$(bus_call org.freedesktop.systemd1 /org/freedesktop/systemd1 org.freedesktop.systemd1.Manager ListUnits 2>/dev/null) || units=
fi

owner()
{
    if [ -z "$names" ]; then
        printf unavailable
        return
    fi
    case "$names" in
        *\""$1"\"*) printf active ;;
        *) printf no-owner ;;
    esac
}

unit_state()
{
    if [ -z "$units" ]; then
        printf unavailable
        return
    fi
    printf '%s\n' "$units" | awk -F '"' -v unit="$1" '
        {
            for (i = 2; i + 6 <= NF; i += 2) {
                if ($i == unit && $(i + 6) ~ /^(active|inactive|failed|activating|deactivating|reloading|maintenance)$/) {
                    print $(i + 6)
                    found = 1
                    exit
                }
            }
        }
        END { if (!found) print "not-loaded" }
    '
}

display_cards=$(count_nodes /dev/dri/card[0-9]*)
connected_panels=0
for state in /sys/class/drm/card*-DSI-*/status; do
    if [ -r "$state" ] && grep -Fxq connected "$state"; then
        connected_panels=$((connected_panels + 1))
    fi
done
lipstick=unavailable
if command -v pidof >/dev/null 2>&1; then
    lipstick=not-observed
    if pidof lipstick >/dev/null 2>&1; then lipstick=observed; fi
fi
record "display=sampled|scope=drm-and-session|cards=$display_cards|dsi_connected=$connected_panels|lipstick=$lipstick"

touch_nodes=$(grep -Eic '^N: Name=.*(goodix|synaptics|touchscreen|fts[_ -]ts)' /proc/bus/input/devices 2>/dev/null) || :
record "touch=sampled|scope=input-inventory|named_devices=${touch_nodes:-unavailable}"

wireless=0
carrier=0
for iface in /sys/class/net/*; do
    [ -d "$iface" ] || continue
    case "${iface##*/}" in p2p*|ap[0-9]*) continue ;; esac
    [ -e "$iface/phy80211" ] || [ -d "$iface/wireless" ] || continue
    wireless=$((wireless + 1))
    link=$(cat "$iface/carrier" 2>/dev/null) || link=
    if [ "$link" = 1 ]; then carrier=$((carrier + 1)); fi
done
record "wifi=sampled|scope=link-inventory|interfaces=$wireless|carrier=$carrier|connman=$(owner net.connman)"

modems=unavailable
ofono=$(owner org.ofono)
if [ "$ofono" = active ]; then
    modem_summary=$(bus_call org.ofono / org.ofono.Manager GetModems 2>/dev/null) || modem_summary=
    # Discard the payload. Only emit the array count, never identifiers.
    modems=$(printf '%s\n' "$modem_summary" |
        awk '$1 == "a(oa{sv})" && $2 ~ /^[0-9]+$/ { print $2 }')
fi
record "cellular=sampled|scope=control-plane|ofono=$ofono|modems=${modems:-unavailable}"

controllers=0
for controller in /sys/class/bluetooth/hci[0-9]*; do
    [ -d "$controller" ] || continue
    case "${controller##*/hci}" in *[!0-9]*) continue ;; esac
    controllers=$((controllers + 1))
done
record "bluetooth=sampled|scope=controller-inventory|controllers=$controllers|bluez=$(owner org.bluez)"
record "nfc=sampled|scope=controller-inventory|nodes=$(count_nodes /dev/nq-nci /dev/nfc[0-9]*)|daemon=$(owner org.sailfishos.nfc.daemon)"
record "sensors=sampled|scope=service-only|owner=$(owner com.nokia.SensorService)|service=$(unit_state sensorfwd.service)"
record "gnss=sampled|scope=service-only|legacy_bridge_socket=$(unit_state marble-geoclue-bridge.socket)|official_backend=$(unit_state marble-official-gnss.service)|system_engine=$(owner org.freedesktop.GeoClue2)|on_demand_idle_is_not_failure=true"

sound_cards=$(count_nodes /sys/class/sound/card[0-9]*)
pulse=not-observed
if [ -S /run/user/100000/pulse/native ]; then pulse=observed; fi
record "audio=sampled|scope=card-and-socket|cards=$sound_cards|pulseaudio=$pulse"
report_nodes camera /dev/media[0-9]* /dev/video[0-9]*
record "fingerprint=sampled|scope=service-only|fpd=$(unit_state sailfish-fpd.service)|backend=$(unit_state marble-fp-hal.service)"
report_nodes ir /dev/lirc[0-9]*
haptics=0
for mask in /sys/class/input/input*/capabilities/ff; do
    if [ -r "$mask" ] && grep -Eiq '[1-9a-f]' "$mask"; then haptics=$((haptics + 1)); fi
done
record "haptics=sampled|scope=input-inventory|force_feedback_devices=$haptics"

batteries=0
for supply in /sys/class/power_supply/*; do
    if [ -r "$supply/type" ] && grep -Fxq Battery "$supply/type" &&
       [ -r "$supply/status" ] && [ -r "$supply/capacity" ]; then
        batteries=$((batteries + 1))
    fi
done
sleep_mode=unavailable
if [ -r /sys/power/mem_sleep ]; then
    sleep_mode=$(awk 'match($0, /\[(s2idle|shallow|deep)\]/) { print substr($0, RSTART + 1, RLENGTH - 2) }' /sys/power/mem_sleep)
fi
record "power=sampled|scope=supply-and-policy|batteries=$batteries|mem_sleep=${sleep_mode:-unavailable}|mce=$(owner com.nokia.mce)"

usb=not-observed
for state in /sys/class/udc/*/state; do
    if [ -r "$state" ] && grep -Fxq configured "$state"; then usb=configured; fi
done
record "usb=sampled|scope=gadget-policy|udc=$usb|usb_moded=$(unit_state usb-moded.service)"
property_socket=not-observed
if [ -S /dev/socket/property_service ]; then property_socket=observed; fi
record "halium=sampled|scope=service-and-socket|mount=$(unit_state mount-android.service)|container=$(unit_state droid-hal-init.service)|property_socket=$property_socket"

printf 'marble_parity_snapshot=ready|scope=passive|functional_acceptance=not-run\n'
