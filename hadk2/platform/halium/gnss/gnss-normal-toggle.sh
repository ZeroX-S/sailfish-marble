chmod 0755 "$space"
chmod 0755 "$PROBE"
config=/var/lib/location/location.conf
address=unix:path=/run/user/100000/dbus/user_bus_socket
owner() { runuser -u defaultuser -- env DBUS_SESSION_BUS_ADDRESS="$address" XDG_RUNTIME_DIR=/run/user/100000 "$@"; }
power() { dbus-send --system --reply-timeout=2500 --print-reply --dest=net.connman /net/connman/technology/gps net.connman.Technology.GetProperties | awk '/string "Powered"/ {getline; print $NF}'; }
setpower() { owner dbus-send --system --reply-timeout=3000 --print-reply --dest=net.connman /net/connman/technology/gps net.connman.Technology.SetProperty string:Powered "variant:boolean:$1" >/dev/null; }
write_config() { tmp=$(mktemp /var/lib/location/.marble-toggle.XXXXXXXX); cp -p "$config" "$tmp"; cat "$1" > "$tmp"; mv "$tmp" "$config"; }
[ "$(power)" = false ]
systemctl is-active --quiet marble-official-gnss.service
main_pid=$(systemctl show marble-official-gnss.service -p MainPID --value)
original_sha=$(sha256sum "$config" | cut -d ' ' -f1)
cp -p "$config" "$space/original.conf"
changed_sha=
cleanup() {
 rc=$?
 trap - EXIT HUP INT TERM
 if [ "$(power)" != false ]; then setpower false || rc=1; fi
 if [ -n "$changed_sha" ]; then
  if [ "$(sha256sum "$config" | cut -d ' ' -f1)" = "$changed_sha" ]; then write_config "$space/original.conf"; else rc=1; fi
 fi
 [ "$(sha256sum "$config" | cut -d ' ' -f1)" = "$original_sha" ] || rc=1
 for f in original.conf enabled.conf probe; do [ ! -e "$space/$f" ] || unlink "$space/$f"; done
 rmdir "$space"
 printf 'gnss_toggle_cleanup=complete|location-config=restored|gps_power=%s|exit=%s\n' "$(power)" "$rc"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 124' HUP INT TERM
initial=$(owner "$PROBE")
printf '%s\n' "$initial"
printf '%s\n' "$initial" | grep -q '^marble_halium_geoclue_status=1$'
awk '
 /^\[location\]$/ {section=1;found=1;print;print "enabled=true";print "hybris\\enabled=false";print "hybris\\online_enabled=false";next}
 /^\[/ {section=0}
 section && /^(enabled|hybris\\(enabled|online_enabled))=/ {next}
 {print} END {exit !found}
' "$space/original.conf" > "$space/enabled.conf"
write_config "$space/enabled.conf"
changed_sha=$(sha256sum "$config" | cut -d ' ' -f1)
setpower true
[ "$(power)" = true ]
acquisition=$(owner "$PROBE" --observe)
printf '%s\n' "$acquisition"
printf '%s\n' "$acquisition" | grep -Eq '^marble_halium_geoclue_status=(2|3)$' 
setpower false
[ "$(power)" = false ]
sleep 0.3
final_status=$(owner "$PROBE")
printf '%s\n' "$final_status"
printf '%s\n' "$final_status" | grep -q '^marble_halium_geoclue_status=1$' 
[ "$(systemctl show marble-official-gnss.service -p MainPID --value)" = "$main_pid" ]
[ "$(systemctl show marble-official-gnss.service -p NRestarts --value)" = 0 ]
[ -z "$(systemctl --failed --no-legend --no-pager)" ]
rpm -V adaptation-marble-halium-gnss adaptation-marble-halium-official-std geoclue-provider-hybris-binder
printf 'gnss_normal_toggle=ready|backend=stock-geoclue|power=off-on-off|same-service=yes|fresh-fix=not-tested\n'
