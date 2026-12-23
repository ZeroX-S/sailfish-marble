# Append after session initialization. A single fresh diagnostic group and
# instance, filtered to SensorFW threads. No global enable/disable or reset.
t=/sys/kernel/debug/tracing
[ "$(findmnt -rn -o FSTYPE --target "$t")" = tracefs ]
[ -r "$t/uprobe_events" ] && [ -d "$t/instances" ] ||exit 30
[ "$(wc -l < "$t/uprobe_events")" = 0 ]
[ "$(cat "$t/tracing_on"):$(cat "$t/current_tracer")" = 0:nop ]
[ "$(cat /sys/power/suspend_stats/success)" = 0 ]
[ "$(pidof sensorfwd)" = "$p" ]
ad=/usr/lib64/sensord-qt5/libhybrisalsadaptor-qt5.so
ch=/usr/lib64/sensord-qt5/libalssensor-qt5.so
hy=/usr/lib64/libhybrissensorfw-qt5.so.1.0.0
sha256sum -c - <<'PIN'
48b5fedca71c225ad6fb097bcfda800b820ab270720a50df1e3b0208e90366fd  /usr/lib64/sensord-qt5/libhybrisalsadaptor-qt5.so
2bdef16d2bc82ea169c67aa99aa2e298227f114f711496146faae6309194179c  /usr/lib64/sensord-qt5/libalssensor-qt5.so
bed18eca4a194644d1a0edb964faf3e88fd8f43985281e7367ecbfe78b052460  /usr/lib64/libhybrissensorfw-qt5.so.1.0.0
PIN
for library in "$ad" "$ch" "$hy";do
 inode=$(stat -Lc %i "$library")
 [ "$inode" = "$(stat -Lc %i "/proc/$p/root$library")" ]
 awk -v i="$inode" -v f="$library" '$2~/x/ && $5==i && $6==f {found++} END{exit found!=1}' "/proc/$p/maps"
done
group="marbleALS_$(basename "$w"|cut -d. -f2)"
inst=$t/instances/$group
[ ! -e "$inst" ] && [ ! -e "$t/events/$group" ] ||exit 32
mkdir "$inst"
owned=
cleanup_trace(){
 failure=0
 echo 0 > "$inst/tracing_on" ||failure=1
 for key in $owned;do
  if [ -e "$inst/events/$group/$key/enable" ];then
   echo 0 > "$inst/events/$group/$key/enable" ||failure=1
  fi
  echo "-:$group/$key" >> "$t/uprobe_events" ||failure=1
 done
 rmdir "$inst" ||failure=1
 [ ! -e "$inst" ] && [ ! -e "$t/events/$group" ] ||failure=1
 [ "$(wc -l < "$t/uprobe_events")" = 0 ] ||failure=1
 [ "$(cat "$t/tracing_on"):$(cat "$t/current_tracer")" = 0:nop ] ||failure=1
 echo "trace_cleanup=$failure|root_tracing=$(cat "$t/tracing_on")|remaining=$(wc -l < "$t/uprobe_events")"
 return "$failure"
}
echo 0 > "$inst/tracing_on"
echo 64 > "$inst/buffer_size_kb"
echo boot > "$inst/trace_clock"
echo 1 > "$inst/options/event-fork"
threads=$(ls -1 /proc/"$p"/task|tr '\n' ' ')
echo "$threads" > "$inst/set_event_pid"
grep -Fxq "$p" "$inst/set_event_pid"
probe(){
 key=$1;path=$2;args=$3
 printf 'p:%s/%s %s %s\n' "$group" "$key" "$path" "$args" >> "$t/uprobe_events"
 owned="$key $owned"
 event=$inst/events/$group/$key
 if [ "$key" = als_activate ];then
  echo 'handle == 51 || handle == 52' > "$event/filter"
 fi
 echo 1 > "$event/enable"
 [ "$(cat "$event/enable")" = 1 ]
 echo "enabled=$key"
}
probe als_lux "$ch:0xb060" ''
probe als_begin "$ch:0x8650" ''
probe als_end "$ch:0x8820" ''
probe als_start "$ad:0x6fa0" ''
probe als_stop "$ad:0x7e30" ''
probe als_activate "$hy:0x158e0" 'handle=%x1:s32 active=%x2:u8'
probe als_sample "$ad:0x6f40" 'stamp=+0(%x1):s64 handle=+8(%x1):s32 kind=+12(%x1):s32 scalar=+16(%x1):u32'
probe als_emit "$ch:0x81a0" 'stamp=+0(%x1):u64 lux=+8(%x1):u32'
probe als_direct "$ch:0x89f0" 'stamp=+0(%x1):u64 lux=+8(%x1):u32'
probe als_input "$ch:0x945c" 'stamp=+0(%x1):u64 lux=+8(%x1):u32 last=+264(%x22):u32'
probe als_publish "$ch:0x9474" 'stamp=+0(%x1):u64 lux=+8(%x1):u32'
echo "scope=als|event_fork=$(cat "$inst/options/event-fork")|thread_filter=on|events=$(wc -l < "$t/uprobe_events")"
echo 1 > "$inst/tracing_on"
[ "$(cat "$inst/tracing_on")" = 1 ]
for mode in normal standby;do
 [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
 echo "trial=$mode" > "$inst/trace_marker"
 run_client "$mode"
 echo "ended=$mode" > "$inst/trace_marker"
 sleep .4
done
echo 0 > "$inst/tracing_on"
awk '/overrun|dropped events/ {n+=$NF} END{print "trace_loss="n+0;exit(n!=0)}' "$inst"/per_cpu/cpu*/stats
# Only the test-owned phase labels and ALS fields, excluding addresses and other processes.
awk '/als_[a-z]+: /{ for(i=1;i<=NF;i++)if($i~/^als_[a-z]+:$/){
  sub(/:$/,"",$i); printf "event=%s",$i
  for(j=i+1;j<=NF;j++)if($j~/^(stamp|handle|kind|scalar|active|lux|last)=-?[0-9]+$/)printf "|%s",$j
  print ""
 }}
 /tracing_mark_write: (trial|ended)=/ {print "mark="$NF}' "$inst/trace" > "$w/events"
cat "$w/events"
for key in als_lux als_begin als_end als_start als_stop;do
 n=$(grep -c "^event=$key$" "$w/events" || :)
 echo "hits=$key|count=$n"
 [ "$n" -ge 2 ] ||exit 66
done
