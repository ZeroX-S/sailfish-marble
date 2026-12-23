# Both clients subscribe via public SensorFW. The snapshot forwarded to
# the private bus must match a socket frame from the same live session.
[ "$(request lux)" = '(tu) 0 0' ]
start_view
run_client standby > "$w/public"
cat "$w/public"
grep -Fxq 'finished=standby|override=b false|cache=(tu) 0 0' "$w/public"
grep -q '^client_end=0|released=1|' "$w/public"
awk -F'|' '
 /^client=als[|]uid=100000[|]mode=standby[|]connected=1[|]time=/ {split($5,h,"=");begin=h[2]+0}
 /^frame=[1-9][0-9]*[|]t=[1-9][0-9]*[|]lux=[0-9]+$/ {
   split($2,t,"=");split($3,l,"=");stamp=t[2];level=l[2];frames++
   if (!begin || stamp+0 < begin || stamp+0<=prev || level+0>1000000) error=1
   prev=stamp+0
 }
 /^cache=[1-6][|]/ && frames {
   split($2,t,"=");split($3,l,"=")
   if (t[2]==stamp && l[2]==level) count++
 }
 /^client_end=0[|]released=1[|]time=/{split($3,h,"=");end=h[2]+0}
 END { if(error || frames!=1 || count<2 || end<=prev)exit 66;print stamp,level }
' "$w/public" > "$w/record"
chown 0:100000 "$w/record"
chmod 640 "$w/record"
mv "$w/record" "$w/reading"
echo "relayed=$(cat "$w/reading")|uptime=$(cut -d' ' -f1 /proc/uptime)"
wait_view ||exit 68
grep -Fxq 'relay_closed=1' "$w/inner.log"
grep -Fxq 'private_view=complete|system_bus_used=0|source=single-observed-sample' "$w/inner.log"
