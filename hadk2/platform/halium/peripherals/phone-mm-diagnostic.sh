#!/bin/sh
# Inspect the native QRTR control plane for comparison with the Halium RIL.
set -eu
umask 077

[ "$#" = 1 ]
bundle=$1
bb=/marble-net/.watchdog/busybox
[ "$(findmnt -nr -o FSTYPE --target "$bundle")" = tmpfs ]
bus_address=unix:path=$bundle/bus
bus_pid=
mm_pid=
cleanup()
{
    for pid in "$mm_pid" "$bus_pid"; do
        [ -n "$pid" ] || continue
        kill -TERM "$pid" 2>/dev/null || :
    done
    for pid in "$mm_pid" "$bus_pid"; do
        [ -n "$pid" ] || continue
        for _ in 1 2 3 4 5; do
            kill -0 "$pid" 2>/dev/null || break
            sleep 0.2
        done
        kill -KILL "$pid" 2>/dev/null || :
        wait "$pid" 2>/dev/null || :
    done
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

dbus-daemon --session --nofork --address="$bus_address" > "$bundle/bus.log" 2>&1 &
bus_pid=$!
for _ in 1 2 3 4 5; do
    [ ! -S "$bundle/bus" ] || break
    kill -0 "$bus_pid"
    sleep 1
done
[ -S "$bundle/bus" ]
export DBUS_SESSION_BUS_ADDRESS="$bus_address"
"$bundle/lib/ld-linux-aarch64.so.1" --library-path "$bundle/lib" "$bundle/ModemManager" \
    --test-session --filter-policy=STRICT --test-plugin-dir="$bundle/plugins" \
    --log-level=DEBUG > "$bundle/mm.log" 2>&1 &
mm_pid=$!
printf '%s\n' 'marble_halium_mm_diagnostic=started|bus=private|scope=qrtr-discovery'

busctl_mm()
{
    "$bb" timeout -k 1 3 gdbus call --address "$bus_address" \
        --dest org.freedesktop.ModemManager1 "$@" 2>/dev/null
}
modem=
ipa_net=absent
for _ in $(seq 1 26); do
    kill -0 "$mm_pid" 2>/dev/null || break
    if [ -e /sys/class/net/rmnet_ipa0 ]; then ipa_net=present; fi
    objects=$(busctl_mm --object-path /org/freedesktop/ModemManager1 \
        --method org.freedesktop.DBus.ObjectManager.GetManagedObjects || :)
    modem=$(printf '%s\n' "$objects" |
        grep -oE '/org/freedesktop/ModemManager1/Modem/[[:digit:]]+' | head -n 1)
    [ -z "$modem" ] || break
    sleep 2
done
printf 'marble_halium_mm_ipa_net|rmnet_ipa0=%s\n' "$ipa_net"
if [ -z "$modem" ]; then
    printf '%s\n' 'marble_halium_mm_diagnostic=blocked|reason=modem-not-exported'
else
    for property in State PowerState StateFailedReason; do
        result=$(busctl_mm --object-path "$modem" --method org.freedesktop.DBus.Properties.Get \
            org.freedesktop.ModemManager1.Modem "$property" |
            sed -nE 's/^\(<(uint32 |int32 )?(-?[[:digit:]]+)>,\)$/\2/p')
        printf 'marble_halium_mm_property|name=%s|value=%s\n' "$property" "${result:-unavailable}"
    done
fi
for signature in 'QRTR node' 'qcom-soc' 'rmnet_ipa0' 'creating modem' 'at least a QMI port is required' \
    'DeviceNotReady' 'No SIM' 'SIM not inserted' 'initialization failed' \
    'cannot be opened' 'error while loading shared libraries'; do
    count=$(grep -Fic -- "$signature" "$bundle/mm.log" || :)
    printf 'marble_halium_mm_log_count|text=%s|count=%s\n' "$signature" "$count"
done
[ -n "$modem" ]
