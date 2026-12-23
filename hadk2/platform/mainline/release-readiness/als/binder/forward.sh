# The service saw exactly one nonzero-timestamp physical event. Take its
# original integer fields from the inlined SensorFW channel input.
[ "$(grep -c '^event=als_sample|' "$w/events")" = 1 ]
[ "$(grep -c '^event=als_input|' "$w/events")" = 1 ]
[ "$(grep -c '^event=als_activate|handle=51|active=' "$w/events")" = 2 ]
awk -F'|' '
 /^event=als_sample[|]stamp=[1-9][0-9]*[|]handle=51[|]kind=5[|]scalar=[0-9]+$/ {
  split($2,v,"=");ns=v[2]
 }
 /^event=als_input[|]stamp=[1-9][0-9]*[|]lux=[0-9]+[|]last=[0-9]+$/ {
  split($2,a,"=");split($3,b,"=")
  if (ns>0 && int(ns/1000)==a[2] && b[2]>=0 && b[2]<=1000000) {
    print a[2],b[2]
    ok++
  }
 }
 END {exit ok!=1}' "$w/events" > "$w/record"
[ "$(wc -l < "$w/record")" = 1 ]
chown 0:100000 "$w/record"
chmod 640 "$w/record"
mv "$w/record" "$w/reading"
echo "relayed=$(cat "$w/reading")|uptime=$(cut -d' ' -f1 /proc/uptime)"
wait_view ||exit 68
grep -Fxq 'relay_closed=1' "$w/inner.log"
grep -Fxq 'private_view=complete|system_bus_used=0|source=single-observed-sample' "$w/inner.log"
