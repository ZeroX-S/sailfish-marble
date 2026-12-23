#!/bin/sh
# Only the process under test sees the replacement. Clients make their own
# SensorFW subscriptions. They do not wake the panel or use input devices.
set -eu
case "$PWD" in /run/marble-als-session.????????) ;;*)exit 14;;esac
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
bb=/usr/libexec/marble-official/busybox
plugin=/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so
mode=$1
if [ "$mode" = private ];then
 mount --make-rprivate /
 mount --bind "$PWD/from-rpm.so" "$plugin"
 mount -o remount,bind,ro,nodev,nosuid "$plugin"
 [ "$(stat -Lc %d:%i "$plugin")" = "$(stat -Lc %d:%i "$PWD/from-rpm.so")" ]
fi
case "$mode" in
 stock|restored) hash=a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820;;
 private|live) hash=d9c3e8dcb7d1f349f2c22d2f20492fbf0004a068f32085afb563b4fcadbf30ee;;
 *)exit 11;;
esac
echo "$hash  $plugin"|sha256sum -c -
ldd -r "$plugin" >ldd.log 2>&1
if grep -E 'undefined symbol|not found' ldd.log;then exit 15;fi
check(){
 [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] &&
 [ "$(busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor standbyOverride)" = 'b false' ] &&
 [ "$(busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor lux)" = '(tu) 0 0' ]
}
check ||exit 21
echo "mode=$mode|provider=$hash|qt_environment=default"
qpid=
finish(){
 if [ -n "$qpid" ];then wait "$qpid" ||:;fi
}
trap finish EXIT
consumer(){
 capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c "exec env -i PATH=/usr/bin:/bin LC_ALL=C XDG_RUNTIME_DIR=/run/user/100000 $PWD/$1 $2" </dev/null >qt.out 2>&1 &
 qpid=$!
 sleep .55
 kill -0 "$qpid" || { head -8 qt.out;exit 18; }
 awk -v i="$(stat -Lc %i "$plugin")" -v f="$plugin" '$2~/x/&&$6==f&&$5==i{n++}END{print "mapped="n"|uid=100000";exit n!=1}' "/proc/$qpid/maps"
 grep -Eq '^Uid:[[:space:]]+100000[[:space:]]' "/proc/$qpid/status"
 "$bb" timeout -k 2 10 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C XDG_RUNTIME_DIR=/run/user/100000 "$PWD/client" standby </dev/null >native.out
 wait "$qpid" || { head -10 qt.out;exit 32; }
 qpid=
 cat native.out qt.out
 grep -Fxq 'frames=1' native.out
 grep -q '^client_end=0|released=1' native.out
 tick=$(sed -n 's/^frame=1|t=\([1-9][0-9]*\)|lux=[0-9]*$/\1/p' native.out)
 [ -n "$tick" ]
 if [ "$1" = light-reader ];then
  grep -Fq "qt_lux=1|t=$tick|" qt.out
  if [ "$mode" = private ] || [ "$mode" = live ];then
   grep -Fq "qt_ambient=1|t=$tick|" qt.out
   grep -Fq 'light=1|ambient=1|ignored=0|active=0,0' qt.out
  fi
 else
  [ "$(grep -cF '|catalog=1|matched=1|started=1|' qt.out)" = 8 ]
  [ "$(grep -cF 'active_after=0' qt.out)" = 8 ]
  grep '^sensor|QAmbientLightSensor|' qt.out|grep -qF 'increasing=1'
 fi
 sleep .27
 check ||exit 46
 echo "released=$mode|client=$1|timestamp=$tick"
}
consumer light-reader 4300
if [ "$mode" = private ] || [ "$mode" = live ];then consumer sensors '';fi
