# Append to check.sh. No audio, camera frames, user media or other sessions.
set -eu
umask 077
bb=/usr/libexec/marble-official/busybox
knob=/sys/module/qcom_iris/parameters/hfi_dump
[ "$(cat "$knob")" = N ]
[ "$(cat /sys/bus/platform/devices/aa00000.video-codec/power/runtime_status)" = suspended ]
[ "$(cat /sys/module/qcom_iris/refcnt)" = 0 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(od -An -tx1 -v /sys/module/qcom_iris/notes/.note.gnu.build-id|tr -d ' \n')" = 040000001400000003000000474e5500008da097cb88611c0de8f29c00ddcc1dfea81a81 ]
for name in jolla-gallery jolla-mediaplayer;do if pidof "$name" >/dev/null;then exit 1;fi;done
w=$(mktemp -d /run/marble-iris-headers.XXXXXXXX)
cd "$w"
on=0
restore(){
 if [ "$on" = 1 ];then
   echo N > "$knob"
   [ "$(cat "$knob")" = N ] || return 1
   on=0
 fi
}
finish(){
 rc=$?;trap - EXIT HUP INT TERM
 restore || rc=80
 cd /
 rm -rf -- "$w"
 echo "trace_reset=$(cat "$knob")"
 exit "$rc"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM
tar -xf "$PROBE" SHA256SUMS iris-decode fixture.h264-framed
echo 'c8dede68b3824ae5ea036119a0158f6388ace7c05809878f7ab375c211cfd7f8  iris-decode' |sha256sum -c -
echo '01c21b3431d79bc601e48d2b40a9c81e1cd91dce1fbdf3207a5a9ab6bdc40a95  fixture.h264-framed'|sha256sum -c -
chmod 755 iris-decode;chmod 711 "$w";chmod 644 fixture.h264-framed
[ "$(cat /sys/module/qcom_iris/refcnt)" = 0 ]
[ "$(cat "$knob")" = N ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
t0=$(cut -d' ' -f1 /proc/uptime)
echo "begin=$t0"
# A secondary reset in case of disconnect. The readback below is immediate.
( trap '' HUP; sleep 6; if [ -d "$w" ] && [ "$(cat "$knob")" = Y ];then echo N > "$knob";fi ) </dev/null >/dev/null 2>&1 &
guard=$!
on=1
echo Y > "$knob"
"$bb" timeout -k 1 4 runuser -u defaultuser -- "$w/iris-decode" /dev/video0 "$w/fixture.h264-framed" independent </dev/null
restore
t1=$(cut -d' ' -f1 /proc/uptime)
echo "end=$t1"
sleep 1
# For commands with a single packet, its type is word 1 on row 0x20
# and its port/id are words 0/1 on row 0x30. No other fields leave the phone.
journalctl -b -k --no-pager -o short-monotonic | awk -v t0="$t0" -v t1="$t1" '
/^\[/ {
  split($0,a,"]");sub(/^\[[ ]*/,"",a[1])
  if (a[1]+0<t0+0 || a[1]+0>t1+0+0.02) next
  if ($0 ~ /qcom-iris.*session info received 0x6000001: unsupported/) {
    line=$0;sub(/^.*pkt_id=/,"",line);sub(/, flags=.*/,"",line);print "unsupported="line
  }
  if ($0 !~ /iris cmd: /) next
  sub(/^.*iris cmd: /,"")
  if ($1=="00000000:") {pkts=0;kind="";total++}
  if ($1=="00000010:") pkts=$5
  if ($1=="00000020:" && pkts=="00000001") kind=$3
  if ($1=="00000030:" && length(kind)==8 && kind~/^[0-9a-f]+$/ && length($2)==8 && $2~/^[0-9a-f]+$/ && length($3)==8 && $3~/^[0-9a-f]+$/) {
    id=$3;print "request=" $3 "|port=" $2 "|type="kind
    count++
  }
  # First enum only. No buffer addresses or frame data.
  if ($1=="00000040:" && kind=="01000009" && length($2)==8 && $2~/^0000000[0-9a-f]$/) print "buffer="id"|class="$2
}
END {print "total_headers="total"|single_packet_headers="count}'
wait "$guard"
[ "$(cat "$knob")" = N ]
[ "$(cat /sys/module/qcom_iris/refcnt)" = 0 ]
[ "$(cat /sys/bus/platform/devices/aa00000.video-codec/power/runtime_status)" = suspended ]
