#!/bin/sh
# One private trace, hardware function names and the numeric value submitted
# by MCE only. No input capture, locking commands or direct backlight writes.
set -eu
umask 077
action=inspect
case "$action" in inspect|locked) ;; *)exit 3;;esac
mce(){ busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$@"; }
panel=/sys/class/backlight/ae94000.dsi.0
safe(){
 [ "$(cat "$panel/bl_power")" = 4 ] &&
 [ "$(mce get_display_status)" = 's "off"' ] &&
 [ "$(mce get_tklock_mode)" = 's "locked"' ] &&
 [ "$(mce get_inactivity_status)" = 'b true' ] &&
 [ "$(mce get_call_state)" = 'ss "none" "normal"' ]
}
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' <"$panel/device/of_node/compatible" |grep -Fxq xiaomi,marble-m16t-36-0d-0b
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
m=$(pidof mce)
[ "$m" = 335 ]
file=/usr/libexec/marble-official/mce/mce
[ "$(stat -Lc %d:%i "$file")" = "$(stat -Lc %d:%i "/proc/$m/exe")" ]
echo "0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e  $file"|sha256sum -c -
t=/sys/kernel/debug/tracing
[ "$(findmnt -nro FSTYPE --target "$t")" = tracefs ]
snapshot(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|mce=$(pidof mce)|lipstick=$(pidof lipstick)|sensor=$(pidof sensorfwd)|pulse=$(pidof pulseaudio)|dsme=$(pidof dsme-server)"
 echo "tracer=$(cat "$t/current_tracer")|enabled=$(cat "$t/tracing_on")|uprobes=$(wc -l < "$t/uprobe_events")"
}
before=$(snapshot)
echo "$before"
[ "$(cat "$t/current_tracer"):$(cat "$t/tracing_on"):$(wc -l < "$t/uprobe_events")" = nop:0:0 ]
safe ||exit 16
w=$(mktemp -d /run/mbl-panel.XXXXXXXX)
group=mbldsi_${w##*.}
a=$t/instances/$group
b=$t/instances/${group}value
[ ! -e "$a" ] && [ ! -e "$b" ] && [ ! -e "$t/events/$group" ] ||exit 31
owned=''
cleanup(){
 rc=$?
 trap - EXIT HUP TERM INT
 if [ -d "$b" ];then
  echo 0 >"$b/tracing_on" ||rc=62
  for key in $owned;do
   if [ -f "$b/events/$group/$key/enable" ];then echo 0 >"$b/events/$group/$key/enable" ||rc=63;fi
   echo "-:$group/$key" >> "$t/uprobe_events" ||rc=64
  done
  rmdir "$b" ||rc=65
 fi
 if [ -d "$a" ];then
  echo 0 >"$a/tracing_on" ||rc=66
  echo nop >"$a/current_tracer" ||rc=67
  rmdir "$a" ||rc=68
 fi
 rmdir "$w" ||rc=69
 [ "$before" = "$(snapshot)" ] && [ ! -e "$t/events/$group" ] ||rc=70
 echo "cleanup=$rc|panel=$(cat "$panel/bl_power")|lock=$(mce get_tklock_mode)|global=$(cat "$t/tracing_on")|active_probes=$(wc -l < "$t/uprobe_events")"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 86' HUP INT TERM
for f in "$a" "$b";do
 mkdir "$f"
 echo 0 >"$f/tracing_on"
 echo 192 >"$f/buffer_size_kb"
 echo boot >"$f/trace_clock"
done
functions='backlight_device_set_brightness xiaomi_m16t_bl_update_status dsi_host_transfer drm_panel_enable drm_panel_disable drm_panel_prepare drm_panel_unprepare msm_dsi_host_power_on msm_dsi_host_power_off'
echo "$functions" >"$a/set_ftrace_filter"
[ "$(wc -l <"$a/set_ftrace_filter")" = 9 ]
echo function >"$a/current_tracer"
[ "$(cat "$a/current_tracer")" = function ]
echo "$m" >"$b/set_event_pid"
grep -Fxq "$m" "$b/set_event_pid"
printf 'p:%s/setlevel %s:0x3d0f0 level=%%x1:u64\n' "$group" "$file" >>"$t/uprobe_events"
owned=setlevel
printf 'r:%s/result %s:0x3d0f0 ok=$retval:s32\n' "$group" "$file" >>"$t/uprobe_events"
owned="result $owned"
echo 1 >"$b/events/$group/enable"
echo "ready=$group|kernel=$(wc -l <"$a/set_ftrace_filter")|mce=$m|action=$action"
for f in "$a" "$b";do : >"$f/trace";echo 1 >"$f/tracing_on";done
safe ||exit 22
if [ "$action" = locked ];then
 printf 'phase=on\n' >"$a/trace_marker"
 mce req_display_state_on >/dev/null
 for n in 1 2 3 4 5 6 7 8 9 10 11 12;do
  sleep .045
  read -r now unused </proc/uptime
  read -r blank <"$panel/bl_power"
  read -r v <"$panel/brightness"
  echo "sample=$now|power=$blank|driver=$v"
 done
 sleep .6
 if [ "$(mce get_tklock_mode)" = 's "locked"' ] && [ "$(mce get_display_status)" = 's "on"' ] &&
 [ "$(mce get_call_state)" = 'ss "none" "normal"' ] && [ "$(mce get_inactivity_status)" = 'b true' ];then
  printf 'phase=off\n' >"$a/trace_marker"
  mce req_display_state_off >/dev/null
 fi
 sleep .94
fi
for f in "$a" "$b";do
 echo 0 >"$f/tracing_on"
 awk -v names="$functions" -v m="$m" '
 BEGIN{count=split(names,allowed," ");for(i=1;i<=count;i++)name[allowed[i]]=1}
 !/^#/&&match($0,/[0-9]+[.][0-9]+: /){
   row=substr($0,RSTART); who=substr($0,1,RSTART-1);split(row,a," ");sub(/:$/,"",a[1])
   if(a[2] in name){print a[1],a[2],(who~("-"m" +\\[")?"issuer=mce":"issuer=driver")}
   else if(a[2]=="tracing_mark_write:"&&a[3]~/^phase=(on|off)$/)print a[1],a[3]
   else if(a[2]~/^(setlevel|result):$/ && $NF~/^(level|ok)=[0-9]+$/)print a[1],$NF
 }' "$f/trace"
 awk -F: '/^(overrun|commit overrun|dropped events):/{n+=$2}END{print "trace_loss="n+0;exit(n!=0)}' "$f"/per_cpu/cpu*/stats
done
