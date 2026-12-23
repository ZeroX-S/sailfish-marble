#!/bin/sh
# One narrow function-graph view of the count of status buffers serviced.
# No packet data, station identifiers, user processes or network configuration.
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
[ "$b" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
t=/sys/kernel/debug/tracing
[ "$(findmnt -nro FSTYPE --target "$t")" = tracefs ]
n=/sys/class/net/wlan0
[ "$(cat "$n/device/vendor"):$(cat "$n/device/device")" = 0x17cb:0x1103 ]
[ "$(basename "$(readlink -f "$n/device/driver")")" = ath11k_pci ]
state(){
 cat /proc/sys/kernel/random/boot_id
 for v in mce sensorfwd lipstick pulseaudio;do pidof "$v" ||return 1;done
 cat "$t/current_tracer" "$t/tracing_on" "$n/carrier" "$n/operstate" /sys/class/backlight/ae94000.dsi.0/bl_power
 cat "$t/trace_options"|sha256sum
}
valid(){
 [ "$(cat "$n/carrier"):$(cat "$n/operstate")" = 1:up ] &&
 [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] &&
 [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ] &&
 [ "$(cat "$t/current_tracer"):$(cat "$t/tracing_on")" = nop:0 ]
}
valid ||exit 3
[ "$(stat -f -c %T /run)" = tmpfs ]
for extra in "$t"/instances/*/current_tracer;do
 [ ! -f "$extra" ] || [ "$(cat "$extra")" = nop ] ||exit 4
done
initial=$(state)
w=$(mktemp -d /run/marble-idle.XXXXXXXX)
inst=$t/instances/${w##*/}
made=0
restore(){
 ret=$?
 trap - EXIT HUP INT TERM
 if [ "$made" = 1 ];then
  echo 0 >"$inst/tracing_on" ||ret=21
  for opt in funcgraph-abstime funcgraph-retval;do
   if [ -f "$w/$opt" ] && [ -f "$inst/options/$opt" ];then
    cat "$w/$opt" > "$inst/options/$opt" ||ret=22
   fi
  done
  echo nop >"$inst/current_tracer" ||ret=23
  rmdir "$inst" ||ret=24
 fi
 rm -f "$w/funcgraph-abstime" "$w/funcgraph-retval";rmdir "$w" ||ret=25
 valid && [ "$initial" = "$(state)" ] ||ret=26
 echo "cleanup=$ret|end=$b|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|carrier=$(cat "$n/carrier")"
 exit "$ret"
}
trap restore EXIT
trap 'exit 79' HUP TERM INT
mkdir "$inst"; made=1
echo 0 > "$inst/tracing_on"
echo 128 > "$inst/buffer_size_kb"
echo boot > "$inst/trace_clock"
f=ath11k_dp_rx_process_mon_rings
echo "$f" > "$inst/set_ftrace_filter"
[ "$(wc -l < "$inst/set_ftrace_filter")" = 1 ]
grep -Eq '^ath11k_dp_rx_process_mon_rings [[]ath11k[]]$' "$inst/set_ftrace_filter"
echo function_graph > "$inst/current_tracer"
for opt in funcgraph-retval funcgraph-abstime;do
 test -f "$inst/options/$opt" ||{ echo "unsupported=$opt";exit 9; }
 cat "$inst/options/$opt" > "$w/$opt"
 echo 1 >"$inst/options/$opt"
done
[ "$(cat "$inst/options/funcgraph-retval")" = 1 ]
: > "$inst/trace"
capture(){
 read -r stamp unused </proc/uptime
 read -r rx <"$n/statistics/rx_packets"
 read -r tx <"$n/statistics/tx_packets"
 read -r d <"$n/statistics/rx_dropped"
 read -r re <"$n/statistics/rx_errors"
 read -r te <"$n/statistics/tx_errors"
 echo "point=$1|t=$stamp|rx=$rx|tx=$tx|drop=$d|rxerr=$re|txerr=$te"
}
first=$(capture first)
echo 1 >"$inst/tracing_on"
sleep 8
echo 0 >"$inst/tracing_on"
last=$(capture last)
echo "boot=$b|run=${w##*/}|abi=ath11k_dp_rx_process_mon_rings"
echo "$first"
echo "$last"
taskset -c 0 nice -n 19 awk '
/ath11k_dp_rx_process_mon_rings\(\)/ {
  n++;v=$NF;sub(/;$/,"",v)
  if(v~/^(0x[0-9a-f]{1,2}|[0-9]{1,3})$/ && $1~/^[0-9]+[.][0-9]+$/ && $2~/^[0-7]\)$/){
    sub(/\)$/,"",$2);print $1,$2,v;ok++
  }else if(n<=2) {
    print "format="NF"|first="($1~/^[0-9.]+$/?"time":"other")"|second="($2~/^[0-7]\)$/?"cpu":"other")"|last="($NF~/^0x[0-9a-f]+;?$/?"hex":"other")
  }
}
END{print "rows="n+0"|accepted="ok+0;exit(!n || n!=ok)}' "$inst/trace"
awk -F: '/^(overrun|commit overrun|dropped events):/{n+=$2}END{print "trace_loss="n+0;exit(n!=0)}' "$inst"/per_cpu/cpu*/stats
