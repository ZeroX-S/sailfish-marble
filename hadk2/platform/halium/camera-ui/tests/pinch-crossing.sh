pid=$(pidof jolla-camera)
case "$pid" in ''|*' '*) exit 1;; esac
[ "$(rpm -q jolla-camera)" = jolla-camera-1.3.19-1.13.1.jolla.marble2.aarch64 ]
start_ticks=$(awk '{print $22}' /proc/$pid/stat)
[ "$(awk '{print $22}' /proc/$pid/stat)" = "$start_ticks" ]
address=unix:path=/run/user/100000/dbus/user_bus_socket
owner() { runuser -u defaultuser -- env DBUS_SESSION_BUS_ADDRESS="$address" XDG_RUNTIME_DIR=/run/user/100000 "$@"; }
selected() { owner dconf read /apps/jolla-camera/deviceId; }
logs() { journalctl -b _PID="$pid" --no-pager -o cat; }
dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request com.nokia.mce.request.req_display_state_on >/dev/null
dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request com.nokia.mce.request.req_tklock_mode_change string:unlocked >/dev/null
owner dbus-send --session --type=method_call --dest=com.jolla.camera / com.jolla.camera.ui.showViewfinder variant:string:image
sleep 2
[ "$(gdbus call --address "$address" --timeout 3 --dest org.nemomobile.lipstick --object-path / --method org.nemomobile.compositor.privateTopmostWindowProcessId | grep -Eo '[0-9]+' | tail -1)" = "$pid" ]
start=$(date +%s)
before_wide=$(logs | grep -c 'marble_unified_zoom=switch.*|from=0|to=2' || :)
printf 'unified_pinch_intent=shrink|span=8000-to-700|duration_ms=1800\n'
"$PROBE" pinch 8000 700 60
for attempt in $(seq 1 60); do
 if [ "$(selected)" = "'2'" ] && logs | tail -3 | grep -q 'marble_unified_zoom=applied.*|logical=0.600|device=2|digital=1.000'; then break; fi
 sleep 0.1
done
[ "$(selected)" = "'2'" ]
[ "$(logs | grep -c 'marble_unified_zoom=switch.*|from=0|to=2')" -gt "$before_wide" ]
logs | grep 'marble_unified_zoom=applied' | tail -1 | grep '|logical=0.600|device=2|digital=1.000'
printf 'unified_pinch_state=ready|device=2|logical=0.600|digital=1.000\n'
before_main=$(logs | grep -c 'marble_unified_zoom=switch.*|from=2|to=0' || :)
printf 'unified_pinch_intent=expand|span=700-to-8000|duration_ms=1800\n'
"$PROBE" pinch 700 8000 60
for attempt in $(seq 1 60); do
 if [ "$(selected)" = "'0'" ] && logs | tail -3 | grep -q 'marble_unified_zoom=applied.*|device=0'; then break; fi
 sleep 0.1
done
[ "$(selected)" = "'0'" ]
[ "$(logs | grep -c 'marble_unified_zoom=switch.*|from=2|to=0')" -gt "$before_main" ]
logs | grep 'marble_unified_zoom=applied' | tail -1 | grep '|device=0'
[ "$(pidof jolla-camera)" = "$pid" ]
[ "$(awk '{print $22}' /proc/$pid/stat)" = "$start_ticks" ]
journalctl -b _PID="$pid" --since "@$start" --no-pager -o cat | grep -E 'marble_unified_zoom|marble_focus_capabilities|marble_viewfinder_(transition|preview_rotation)'
printf 'sailfish_test=ready|run=wave11g-pinch-crossing|package=jolla-camera-1.3.19-1.13.1.jolla.marble2.aarch64|pid=%s|checks=6/6\n' "$pid"
