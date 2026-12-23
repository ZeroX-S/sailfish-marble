address=unix:path=/run/user/100000/dbus/user_bus_socket
owner() { runuser -u defaultuser -- env DBUS_SESSION_BUS_ADDRESS="$address" XDG_RUNTIME_DIR=/run/user/100000 "$@"; }
top() { gdbus call --address "$address" --timeout 3 --dest org.nemomobile.lipstick --object-path / --method org.nemomobile.compositor.privateTopmostWindowProcessId | grep -Eo '[0-9]+' | tail -1; }
frames() { journalctl -b _PID="$camera" --no-pager -o cat | grep -Fc 'marble_viewfinder_transition=presenting' || :; }
camera=$(pidof jolla-camera)
case "$camera" in ''|*' '*) exit 1;; esac
start_ticks=$(awk '{print $22}' /proc/$camera/stat)
[ "$(awk '/^Uid:/ {print $2}' /proc/$camera/status)" = 100000 ]
tr '\000' ' ' < /proc/$camera/cmdline | grep -q '^/usr/bin/jolla-camera '
[ "$(rpm -q adaptation-marble-halium-camera-viewfinder)" = adaptation-marble-halium-camera-viewfinder-0.1-56.9.7.aarch64 ]
[ "$(awk '/^NoNewPrivs:/ {print $2}' /proc/$camera/status)" = 1 ]
expected_zoom=$(journalctl -b _PID="$camera" --no-pager -o cat | grep marble_unified_zoom=applied | tail -1 | sed -n 's/.*|logical=\([^|]*\)|device=.*/\1/p')
expected_device=$(owner dconf read /apps/jolla-camera/deviceId)
[ -n "$expected_zoom" ]
for cycle in 1 2; do
 dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request com.nokia.mce.request.req_display_state_on >/dev/null
 dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request com.nokia.mce.request.req_tklock_mode_change string:unlocked >/dev/null
 owner dbus-send --session --type=method_call --dest=com.jolla.camera / com.jolla.camera.ui.showViewfinder variant:string:image
 for n in $(seq 1 30); do [ "$(top)" = "$camera" ] && break; sleep 0.1; done
 printf 'camera_cover_stage=foreground|cycle=%s|top=%s|expected=%s\n' "$cycle" "$(top)" "$camera"
 [ "$(top)" = "$camera" ]
 sleep 2
 before=$(frames)
 printf 'camera_cover_stage=swipe|cycle=%s|render_generations=%s\n' "$cycle" "$before"
 "$PROBE" home-swipe
 for n in $(seq 1 20); do [ "$(top)" = "$camera" ] || break; sleep 0.1; done
 printf 'camera_cover_stage=after-swipe|top=%s|camera=%s\n' "$(top)" "$camera"
 [ "$(top)" != "$camera" ]
 sleep 3.2
 [ "$(pidof jolla-camera)" = "$camera" ]
 owner dbus-send --session --type=method_call --dest=com.jolla.camera / com.jolla.camera.ui.showViewfinder variant:string:image
 for n in $(seq 1 35); do
  after=$(frames)
  if [ "$(top)" = "$camera" ] && [ "$after" -gt "$before" ]; then break; fi
  sleep 0.1
 done
 [ "$(top)" = "$camera" ] && [ "$after" -gt "$before" ]
 [ "$(awk '{print $22}' /proc/$camera/stat)" = "$start_ticks" ]
 sleep 1
 [ "$(owner dconf read /apps/jolla-camera/deviceId)" = "$expected_device" ]
 journalctl -b _PID="$camera" --no-pager -o cat | grep marble_unified_zoom=applied | tail -1 | grep "|logical=$expected_zoom|device="
 printf 'camera_cover_cycle=ready|cycle=%s|input=event2-edge-swipe|same-pid=%s|new-render-generations=%s\n' "$cycle" "$camera" "$((after-before))"
done
journalctl -b _PID="$camera" --no-pager -o cat | grep -F marble_viewfinder_transition | tail -12
printf 'camera_cover_lifecycle=ready|cycles=2|single-app-process=yes\n'
