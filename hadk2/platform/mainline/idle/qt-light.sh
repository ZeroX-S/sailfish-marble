# Compare the same app as an ordinary user on the installed Qt paths.
# No global Qt environment or service change. A second client supplies
# a bounded standby override so the display can stay off.
echo 'a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820  /usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so
b9c2ec3a7350d16e16a192ec6c0ffdf32bd6fb86de4f4132314e7d468100a560  /usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so'|sha256sum -c -
echo "bbd4c23cc700b95b0324ce07b2502655bf01ac30171d7fd79fa68c750f7baf68  $w/light-reader"|sha256sum -c -
chmod 755 "$w/light-reader"
do_qt(){
 [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
 [ "$(request standbyOverride)" = 'b false' ]
 echo "qt_path=$1"
 taskset -c 0 nice -n 19 capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c "exec env -i PATH=/usr/bin:/bin LC_ALL=C XDG_RUNTIME_DIR=/run/user/100000 QT_PLUGIN_PATH=$1 $w/light-reader 4100" </dev/null >"$w/out" 2>&1 &
 qpid=$!
 sleep .56
 if ! kill -0 "$qpid" 2>/dev/null;then cat "$w/out";wait "$qpid";exit 49;fi
 awk '$2~/x/ && $6~/libqtsensors_sensorfw.so$/ {print "actual="$6}' "/proc/$qpid/maps" |sort -u
 grep -Fq "$1/sensors/libqtsensors_sensorfw.so" "/proc/$qpid/maps" || { wait "$qpid" ||:;cat "$w/out";exit 50; }
 run_client standby
 result=0
 wait "$qpid" ||result=$?
 cat "$w/out"
 [ "$result" = 0 ]
 sleep .15
 echo "after_qt=$(request lux)|override=$(request standbyOverride)"
}
do_qt /usr/lib64/qt5/plugins
do_qt /usr/lib64/marble-als/qt5/plugins
