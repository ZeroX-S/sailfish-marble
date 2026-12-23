# Run after check.sh, with only the codec devices visible to video4linux2.
# Private registry to avoid modifying the camera or user's media cache.
set -eu
umask 077
w=$(mktemp -d /run/marble-gst-video.XXXXXXXX)
cd "$w"
bb=/usr/libexec/marble-official/busybox
before="$(pidof pulseaudio) $(pidof lipstick) $(pidof sensorfwd) $(systemctl show marble-halium-camera.service -p MainPID)"
cleanup(){
 rc=$?;trap - EXIT TERM INT HUP
 cd /
 rm -rf -- "$w"
 sleep 3
 [ "$before" = "$(pidof pulseaudio) $(pidof lipstick) $(pidof sensorfwd) $(systemctl show marble-halium-camera.service -p MainPID)" ]||rc=11
 [ "$(cat /sys/module/qcom_iris/refcnt)" = 0 ]||rc=12
 [ "$(cat /sys/bus/platform/devices/aa00000.video-codec/power/runtime_status)" = suspended ] || rc=13
 echo gst_cleanup="$rc"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 2' HUP INT TERM
tar -xf "$PROBE"
sha256sum -c gst.sha256
chmod 755 gst-check
if [ -f qt-player ];then
 chmod 755 qt-player
 echo 'abc8c12a145758137e0c7dbd5c07ff7bfa0c79242aa26bbf406ad30dcbe0b47f  /usr/lib64/qt5/plugins/mediaservice/libgstmediaplayer.so' | sha256sum -c -
fi
chmod 644 fixture.h264-framed
chmod 711 "$w"
mkdir plugins cache
chmod 755 plugins
chown defaultuser cache
for n in videofilter isomp4 app coreelements video4linux2 libav playback videoparsersbad typefindfunctions videoconvertscale;do
 f=/usr/lib64/gstreamer-1.0/libgst$n.so
 if [ "$n" = video4linux2 ] && [ -f use-installed ]; then
  rpm -V --noscripts adaptation-marble-gst-iris
  f=/usr/lib64/marble-iris/gstreamer-1.0/libgstvideo4linux2.so
  echo "739ac03dd1e1c6b7cb113ac5c3891042301490bcdb21148442525980ae3e0ba0  $f"|sha256sum -c -
 elif [ "$n" = video4linux2 ] && [ -f libgstvideo4linux2.so ]; then
  f=$PWD/libgstvideo4linux2.so
  chmod 755 "$f"
 fi
 if [ "$n" = video4linux2 ];then sha256sum "$f";fi
 [ -r "$f" ]
 ln -s "$f" "plugins/libgst$n.so"
done
cat > run <<'INNER'
set -eu
mount --make-rprivate /
for dev in /dev/video*;do
 case "$dev" in /dev/video0|/dev/video1)continue;;esac
 [ -c "$dev" ] || exit 5
 mount --bind /dev/null "$dev"
 [ "$(stat -c '%t:%T' "$dev")" = '1:3' ] || exit 6
done
[ "$(stat -Lc '%t:%T' /dev/video0)" = 51:0 ]
[ "$(stat -Lc '%t:%T' /dev/video1)" = 51:1 ]
irq(){ awk '/[ ]iris$/ {s=0;for(i=2;i<=9;i++)s+=$i;print s}' /proc/interrupts; }
extra=""
if [ -f trial-hd ];then extra=MARBLE_HD=1;fi
if [ -f trial-nocodec ];then
 mount --bind /dev/null /dev/video0
 mount --bind /dev/null /dev/video1
fi
for m in "$@";do
 i=$(irq); rc=0
 echo "start_mode=$m"
 program=$PWD/gst-check
 if [ "$m" = qt ];then
  [ -s cache/check.mp4 ]
  program=$PWD/qt-player
 fi
 /usr/libexec/marble-official/busybox timeout -k 2 14 runuser -u defaultuser -- env -i $extra HOME="$PWD/cache" PATH=/usr/bin:/bin LC_ALL=C \
   GST_REGISTRY="$PWD/cache/registry.bin" GST_REGISTRY_FORK=no GST_REGISTRY_UPDATE=yes GST_DEBUG_NO_COLOR=1 GST_DEBUG=1 GST_PLUGIN_PATH_1_0="$PWD/plugins" GST_PLUGIN_SYSTEM_PATH_1_0= \
   PULSE_SERVER=unix:/run/marble-no-audio XDG_CACHE_HOME="$PWD/cache" "$program" "$m" </dev/null || rc=$?
 j=$(irq);echo "result_mode=$m|rc=$rc|irq_delta=$((j-i))"
 [ "$rc" -eq 0 ] || exit "$rc"
done
INNER
"$bb" timeout -k 1 55 unshare -m /bin/sh "$w/run" $MODES
