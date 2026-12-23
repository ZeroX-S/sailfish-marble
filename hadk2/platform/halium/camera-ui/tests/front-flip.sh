pid=$(pidof jolla-camera)
case "$pid" in ''|*' '*) exit 1;; esac
[ "$(rpm -q jolla-camera)" = jolla-camera-1.3.19-1.13.1.jolla.marble2.aarch64 ]
start_ticks=$(awk '{print $22}' /proc/$pid/stat)
address=unix:path=/run/user/100000/dbus/user_bus_socket
owner() { runuser -u defaultuser -- env DBUS_SESSION_BUS_ADDRESS="$address" XDG_RUNTIME_DIR=/run/user/100000 "$@"; }
selected() { owner dconf read /apps/jolla-camera/deviceId; }
logs() { journalctl -b _PID="$pid" --no-pager -o cat; }
dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request com.nokia.mce.request.req_display_state_on >/dev/null
dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request com.nokia.mce.request.req_tklock_mode_change string:unlocked >/dev/null
owner dbus-send --session --type=method_call --dest=com.jolla.camera / com.jolla.camera.ui.showViewfinder variant:string:image
sleep 2
start=$(date +%s)
[ "$(selected)" = "'0'" ]
"$PROBE" tap 9100 20350
for attempt in $(seq 1 50); do
 if [ "$(selected)" = "'1'" ] && logs | tail -5 | grep -q 'rear_correction=0.*front_mirror=1'; then break; fi
 sleep 0.1
done
[ "$(selected)" = "'1'" ]
logs | tail -6 | grep 'rear_correction=0.*front_mirror=1'
printf 'unified_front_flip=ready|device=1|rear_correction=0|front_mirror=1\n'
sleep 1
"$PROBE" tap 9100 20350
for attempt in $(seq 1 50); do
 if [ "$(selected)" = "'0'" ] && logs | tail -4 | grep -q 'marble_unified_zoom=applied.*|logical=4.000|device=0|digital=4.000'; then break; fi
 sleep 0.1
done
[ "$(selected)" = "'0'" ]
logs | grep 'marble_unified_zoom=applied' | tail -1 | grep '|logical=4.000|device=0|digital=4.000'
printf 'unified_rear_flip_return=ready|device=0|logical=4.000|digital=4.000\n'
journalctl -b _PID="$pid" --since "@$start" --no-pager -o cat | grep -E 'marble_focus_capabilities|marble_unified_zoom|marble_viewfinder_(preview_rotation|transition)'
[ "$(awk '{print $22}' /proc/$pid/stat)" = "$start_ticks" ]
printf 'sailfish_test=ready|run=wave11g-front-flip|package=jolla-camera-1.3.19-1.13.1.jolla.marble2.aarch64|pid=%s|checks=3/3\n' "$pid"
