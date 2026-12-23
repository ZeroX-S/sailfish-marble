#!/bin/sh
# Monitor a single locked, idle display cycle without input injection, access
# to app content, preference changes or any changes to sensor subscriptions.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
mode=observe
mce(){ busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$@"; }
read_sensor(){ busctl --system --timeout=2 --auto-start=no call com.nokia.SensorService "/SensorManager/$1" "$2" "$3"; }
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
rpm -V --noscripts adaptation-marble-sensor-inventory adaptation-marble-sensorfw-als
bl=/sys/class/backlight/ae94000.dsi.0
kg=/sys/class/kgsl/kgsl-3d0
kms=/sys/kernel/debug/dri/1/state
tts=/sys/kernel/debug/tracing
[ "$(findmnt -nro FSTYPE --target "$tts")" = tracefs ]
[ "$(cat "$kg/gpu_model")" = Adreno730v3 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
allow(){
 [ "$(mce get_display_status)" = 's "off"' ] &&
 [ "$(mce get_tklock_mode)" = 's "locked"' ] &&
 [ "$(mce get_inactivity_status)" = 'b true' ] &&
 [ "$(mce get_call_state)" = 'ss "none" "normal"' ] &&
 [ "$(cat "$bl/bl_power")" = 4 ] &&
 [ "$(cat "$kg/device/power/runtime_status")" = suspended ]
}
allow ||exit 11
lip=$(pidof lipstick)
[ "$lip" = 14607 ] && [ "$(pidof sensorfwd)" = 28900 ] ||exit 13
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
identity(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
 for n in mce dsme-server lipstick pulseaudio sensorfwd usb_moded;do
  p=$(pidof "$n") ||return 1
  echo "service=$n|pid=$p|ticks=$(awk '{print $22}' "/proc/$p/stat")"
 done
 echo "global=$(cat "$tts/tracing_on")|tracer=$(cat "$tts/current_tracer")|kgsl=$(cat "$tts/events/kgsl/enable")"
}
before=$(identity)
echo "$before"
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
w=$(mktemp -d /run/mbl-panel.XXXXXXXX)
case "$w" in /run/mbl-panel.????????) ;;*)exit 14;;esac
inst=$tts/instances/${w##*/}
made=0
finish(){
 rc=$?
 trap - EXIT INT TERM HUP
 if [ "$made" = 1 ];then
  echo 0 >"$inst/tracing_on" ||rc=70
  echo 0 >"$inst/events/kgsl/enable" ||rc=71
  rmdir "$inst" ||rc=72
 fi
 rm -rf -- "$w"
 [ "$before" = "$(identity)" ] ||rc=73
 echo "cleanup=$rc|panel=$(cat "$bl/bl_power")|lock=$(mce get_tklock_mode)|failed=$(systemctl --failed --no-legend|wc -l)"
 exit "$rc"
}
trap finish EXIT
trap 'exit 60' INT TERM HUP
threads(){ for d in "/proc/$lip/task/"*;do echo "${d##*/}";done; }
sample(){
 read -r up rest </proc/uptime
 lock=$(mce get_tklock_mode)
 if [ "$lock" != 's "locked"' ];then echo 'stop=other-activity';return 1;fi
 state=$(mce get_display_status)
 brightness=$(cat "$bl/brightness")
 active=$(awk '/^crtc\[95\]/{r=1;next} r && /active=/{print $1;exit}' "$kms")
 echo "sample=$up|state=$state|$active|power=$(cat "$bl/bl_power")|driver=$brightness|lux=$(read_sensor alssensor local.ALSSensor lux)|prox=$(read_sensor proximitysensor local.ProximitySensor proximity)|kgsl=$(cat "$kg/device/power/runtime_status")"
}
faults(){
 echo "checkpoint=$1|gpu=$(cat "$kg/gpufaults")|page=$(tail -1 "$kg/pagefaults")"
}
echo "test=$mode|run=${w##*/}"
faults start
threads >"$w/tids"
mkdir "$inst"
made=1
echo 0 >"$inst/tracing_on"
echo 1024 >"$inst/buffer_size_kb"
echo boot >"$inst/trace_clock"
for e in kgsl_gen7_irq_status kgsl_issueibcmds adreno_cmdbatch_submitted adreno_cmdbatch_retired kgsl_pwr_set_state;do echo 1 > "$inst/events/kgsl/$e/enable";done
: >"$inst/trace"
echo 1 >"$inst/tracing_on"
sample
allow ||exit 20
if [ "$mode" = locked-cycle ];then
 echo 'phase=lockscreen' >"$inst/trace_marker"
 mce req_display_state_on >/dev/null
 echo 'requested=display-on|lock=unchanged'
elif [ "$mode" != observe ];then exit 24;fi
i=0
while [ "$i" -lt 23 ];do
 sleep .36
 sample ||break
 i=$((i+1))
done
if [ "$mode" = locked-cycle ] && [ "$(mce get_tklock_mode)" = 's "locked"' ] &&
 [ "$(mce get_call_state)" = 'ss "none" "normal"' ] && [ "$(mce get_inactivity_status)" = 'b true' ] &&
 [ "$(mce get_display_status)" = 's "on"' ];then
 echo 'phase=return' >"$inst/trace_marker"
 mce req_display_state_off >/dev/null
 echo 'requested=display-off|lock=unchanged'
else
 echo 'off=normal-policy'
fi
sleep 1
sample ||:
echo 0 >"$inst/tracing_on"
threads >>"$w/tids"
awk 'NR==FNR {lip[$1]=1;next}
  /: (kgsl_|adreno_|tracing_mark_write:)/ {
   if(!match($0,/[0-9]+[.][0-9]+: [a-z0-9_]+:/))next
   prefix=substr($0,1,RSTART-1);line=substr($0,RSTART)
   who="other"
   if(match(prefix,/-[0-9]+ +\[/)){v=substr(prefix,RSTART+1,RLENGTH-2)+0;if(v in lip)who="lipstick"}
   split(line,a," ")
   sub(/:$/,"",a[1]);sub(/:$/,"",a[2])
   if(a[2]=="kgsl_gen7_irq_status"&&line!~/AHBERROR/)next
   printf "%s %s",a[1],a[2]
   if(a[2]=="kgsl_issueibcmds")printf " owner=%s",who
   for(i=3;i<=length(a);i++)if(a[i]~/^(state|status|ctx|ts|result|recovery|phase|inflight)=[a-zA-Z0-9_|+-]+,?$/)printf " %s",a[i]
   print ""
  }' "$w/tids" "$inst/trace"
awk -F: '/^(overrun|commit overrun|dropped events):/{n+=$2}END{print "loss="n+0;exit(n!=0)}' "$inst"/per_cpu/cpu*/stats
faults end
