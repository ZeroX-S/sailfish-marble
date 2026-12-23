# Concatenate after check.sh. Both devices must be the idle M2M codec.
set -eu
umask 077
bb=/usr/libexec/marble-official/busybox
[ "$(stat -Lc '%t:%T' /dev/video0)" = 51:0 ]
[ "$(stat -Lc '%t:%T' /dev/video1)" = 51:1 ]
id -Gn defaultuser|tr ' ' '\n'|grep -Fxq video
p=/sys/bus/platform/devices/aa00000.video-codec/power
state(){
 cat /proc/sys/kernel/random/boot_id
 for n in lipstick pulseaudio mce dsme-server sensorfwd;do pidof "$n";done
 systemctl show marble-halium-camera.service -p MainPID -p NRestarts
}
snapshot=$(state)
irq(){ awk '/[ ]iris$/ {s=0;for(i=2;i<=9;i++)s+=$i;print s}' /proc/interrupts; }
before=$(irq)
uptime=$(cut -d' ' -f1 /proc/uptime)
power0=$(cat "$p/runtime_active_time")
w=$(mktemp -d /run/marble-iris.XXXXXXXX)
cd "$w"
cleanup(){
 rc=$?; trap - EXIT HUP INT TERM
 cd /
 rm -rf -- "$w"
 sleep 3
 after=$(irq)
 echo "iris_irq=$before,$after|power=$(cat "$p/runtime_status")|active_ms=$power0,$(cat "$p/runtime_active_time")|refs=$(cat /sys/module/qcom_iris/refcnt)"
 journalctl -b -k --no-pager -o short-monotonic |awk -v st="$uptime" '{ t=$2;gsub(/[^0-9.]/,"",t); if(t+0>st+0 && $0 ~ /[Ii]ris|vpu20|BUG:|Oops:|Unhandled context fault|smmu.*[Ff]ault|[Ss]ubsys.*crash|Call trace:/)print substr($0,1,200)}' |tail -15
 [ "$snapshot" = "$(state)" ] || rc=4
 [ "$(cat /sys/module/qcom_iris/refcnt)" = 0 ] || rc=5
 [ "$after" -gt "$before" ] || rc=6
 [ "$(cat "$p/runtime_status")" = suspended ] || rc=7
 echo "iris_cleanup=$rc"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 2' HUP INT TERM
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
echo '01c21b3431d79bc601e48d2b40a9c81e1cd91dce1fbdf3207a5a9ab6bdc40a95  fixture.h264-framed'|sha256sum -c -
chmod 755 iris-encode iris-decode
chmod 644 fixture.h264-framed
chmod 711 "$w"
probe(){ "$bb" timeout -k 2 20 runuser -u defaultuser -- "$@" </dev/null; }
echo 'action=independent_decode'
probe ./iris-decode /dev/video0 fixture.h264-framed independent
echo "irq_after_decode=$(irq)"
echo 'action=synthetic_encode'
probe ./iris-encode /dev/video1 > coded
[ "$(stat -c %s coded)" -le 524320 ]
chmod 644 coded
sha256sum coded
echo "irq_after_encode=$(irq)"
echo 'action=roundtrip_decode'
probe ./iris-decode /dev/video0 coded roundtrip
echo "irq_after_roundtrip=$(irq)"
