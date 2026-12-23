#!/bin/sh
# Read only. Default prints a pending state without masking a verification error.
# Set EXPECT_LOADED=1 only for an acceptance run after an authorized boot.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
[ "$(uname -r)" = 7.2.8 ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b"
observer=$(rpm -q adaptation-marble-dsme-temperature)
case "$observer" in
 adaptation-marble-dsme-temperature-0.1-1.aarch64)
    thermal_sha=53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225
    thermal_header=10e017bcaa57913de104a7eafcd8c84771331eb8;;
 adaptation-marble-dsme-temperature-0.1-1.current2.aarch64)
    thermal_sha=7c383b5c841016c065de7a3e45784153f68f7905ebd15e4ef277e74a39049919
    thermal_header=69853de64eb4718c820424c11c37cc44e3dbd58d;;
 *) echo "unexpected_temperature_package=$observer";exit 1;;
esac
[ "$(rpm -q --qf '%{SHA1HEADER}' "$observer")" = "$thermal_header" ]
mem=$(rpm -q adaptation-marble-mce-memory)
case "$mem" in
 adaptation-marble-mce-memory-0.1-1.aarch64) mem_sha=e5c830cb65465d66f036c498fde18b09a017507dfde862d752750ac95fea1640;;
 adaptation-marble-mce-memory-0.1-2.aarch64) mem_sha=93ff94534aff3796ff49f7e8ae17c6c9836451e40df6bc9cada46880bee3678c;;
 *) echo "unexpected_memory_package=$mem";exit 1;;
esac
light=$(rpm -q adaptation-marble-sensorfw-als)
legacy_light=7bb3f8784aab49fcd04beaa392dee253ab97d1c0d5cfa2074e6cef13bcb0b89f
new_light=5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96
light_sha=$new_light
inventory=
qt_sha=a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820
case "$light" in
 adaptation-marble-sensorfw-als-0.15.3-1.aarch64)
    light_sha=$legacy_light;light_header=b27ca654a7f18caaf1fae7689369360c245e69dc;;
 adaptation-marble-sensorfw-als-0.15.3-3.aarch64)
    light_header=c08d0993d69bea3d85b64832de58d224b5f50f08
    if rpm -q adaptation-marble-sensor-inventory >/dev/null;then inventory=adaptation-marble-sensor-inventory-0.1-1.aarch64;fi;;
 adaptation-marble-sensorfw-als-0.15.3-4.aarch64)
    light_header=8adddff0f975ebb65349b7aa1e36b871c9621c29
    inventory=adaptation-marble-sensor-inventory-0.1-2.aarch64
    qt_sha=d9c3e8dcb7d1f349f2c22d2f20492fbf0004a068f32085afb563b4fcadbf30ee
    [ "$(rpm -q --qf '%{SHA1HEADER}' qt5-qtsensors-plugin-sensorfw)" = b3afcdca71457dd592ed4829c786b9002931a15f ];;
 *) echo "unexpected_light_package=$light";exit 1;;
esac
[ "$(rpm -q --qf '%{SHA1HEADER}' "$light")" = "$light_header" ]
qt_plugin=/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so
echo "$qt_sha  $qt_plugin
$light_sha  /usr/lib64/marble-als/libalssensor-qt5.so" |sha256sum -c -
rpm -V --noscripts qt5-qtsensors-plugin-sensorfw
set -- adaptation-marble-ssu-devices-0.1-2.noarch adaptation-marble-iris-firmware-path-0.1-1.noarch \
 "$mem" "$observer" \
 "$light" adaptation-marble-gst-iris-1.28.6-2.aarch64 \
 adaptation-marble-gallery-iris-0.1-1.noarch
if [ -n "$inventory" ];then
 set -- "$@" "$inventory"
 [ "$(ssu-sysinfo -f|grep -cx Feature_LightSensor)" = 1 ]
fi
disp=
if rpm -q adaptation-marble-mce-display >/dev/null;then
 disp=adaptation-marble-mce-display-1.122.7-2.aarch64
 set -- "$@" "$disp"
 [ "$(rpm -q --qf '%{SHA1HEADER}' "$disp")" = 2c2c89528272bbe6ed9bf48c037e1128f34931c7 ]
fi
rpm -q "$@"
rpm -V --noscripts "$@"
rpm -V --noscripts mce dsme sensorfw-qt5 hybris-libsensorfw-qt5-binder sailjail firejail jolla-gallery gstreamer1.0-plugins-good
rpm -e --test "$@"
echo "rc1_packages=7|total_checked=$#|upstream_owners=8|verify=pass|remove_simulation=pass"
echo "$mem_sha  /usr/lib64/mce/modules/marble-mempsi.so" |sha256sum -c -
echo "$thermal_sha  /usr/lib64/dsme/marble-thermal.so" |sha256sum -c -
sha256sum -c - <<'CHECK'
18002f90f859cc7c63cab9779fd519bb033dd03329aa0c7fb755443a89a63691  /etc/dsme/modules.conf
2bdef16d2bc82ea169c67aa99aa2e298227f114f711496146faae6309194179c  /usr/lib64/sensord-qt5/libalssensor-qt5.so
739ac03dd1e1c6b7cb113ac5c3891042301490bcdb21148442525980ae3e0ba0  /usr/lib64/marble-iris/gstreamer-1.0/libgstvideo4linux2.so
95dd397d4f3deba571eab406613c7052c6ecbad635fbd451af9643af8ee59dd0  /etc/sailjail/permissions/jolla-gallery.profile
35ed6346a4da397373952f8da5d15f1adc39c9051b2c4a99e4c4d6c7262edda3  /usr/lib64/gstreamer-1.0/libgstvideo4linux2.so
62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365  /lib/firmware/qcom/vpu/vpu20_4v.mbn
CHECK
for u in mce dsme sensorfwd marble-halium-camera marble-halium-audio-prepare sshd.socket;do systemctl is-active --quiet "$u";done
echo "features=$(ssu-sysinfo -f|wc -l)"
missing=0
module(){
 pid=$(pidof "$1")
 path=$2
 view=${3:-$path}
 current="/proc/$pid/root$view"
 state=pending
 if [ -f "$current" ] && [ "$(stat -Lc %d:%i "$current")" = "$(stat -Lc %d:%i "$path")" ];then
  ino=$(stat -Lc %i "$path")
  if awk -v i="$ino" -v p="$path" -v v="$view" '$5==i && ($6==p||$6==v) && $2~/x/ && NF==6 {a=1}END{exit !a}' "/proc/$pid/maps";then state=active;fi
 fi
 # RPM can replace an identical plugin file without reloading a service.
 # Verify the old bind and the actual executable map, not the path alone.
 if [ "$state" != active ] && [ "$1" = sensorfwd ] && [ -f "$current" ] &&
    [ "$(sha256sum "$current" |cut -c1-64)" = "$light_sha" ];then
  ino=$(stat -Lc %i "$current")
  if awk -v i="$ino" -v p="$path" -v v="$view" '$5==i&&($6==p||$6==v)&&$2~/x/{ok++}END{exit ok!=1}' "/proc/$pid/maps";then
   state=active
   echo "sensorfw_view=identical-bound-bytes|inode=$ino"
  fi
 fi
 echo "module=$1|state=$state|pid=$pid|path=$path"
 [ "$state" = active ] || missing=$((missing+1))
}
module mce /usr/lib64/mce/modules/marble-mempsi.so
module dsme-server /usr/lib64/dsme/marble-thermal.so
module sensorfwd /usr/lib64/marble-als/libalssensor-qt5.so /usr/lib64/sensord-qt5/libalssensor-qt5.so
if [ "$light_sha" = "$new_light" ];then
 new=/usr/libexec/marble-als/mce
 echo "a0a4a97da2e99471960818bf0462947e126378b20774e038d1ae80b6abcc829d  $new" |sha256sum -c -
 if [ "$(stat -Lc %d:%i "/proc/$(pidof mce)/exe")" = "$(stat -Lc %d:%i "$new")" ];then
  echo 'light_policy=active'
 else
  echo 'light_policy=pending'
  missing=$((missing+1))
 fi
fi
if [ -n "$disp" ];then module mce /usr/lib64/marble-als/display.so /usr/lib64/mce/modules/display.so;fi
if [ "$light_header" = 8adddff0f975ebb65349b7aa1e36b871c9621c29 ];then
 module lipstick "$qt_plugin"
fi
if [ "$(rpm -q libhybris)" = libhybris-0.0.5.58-1.14.1.bso.marble1.aarch64 ];then
 module lipstick /usr/lib64/libhybris-platformcommon.so.1.0.0
fi
for n in battery_temperature core_temperature estimate_surface_temperature;do
 v=$(busctl --system --timeout=3 --auto-start=no call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager "$n")
 echo "$n=$v"
 case "$n" in
   battery_temperature|core_temperature) if [ "$v" = "i -9999" ];then missing=$((missing+1));fi;;
 esac
done
echo "battery_dc=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
v=$(busctl --system --timeout=3 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_memory_level)
echo "memory=$v"
case "$v" in 's "normal"'|'s "warning"'|'s "critical"') ;; *)missing=$((missing+1));;esac
lux=$(busctl --system --timeout=3 --auto-start=no call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor lux || echo not-yet-queried)
echo "sensorfw_lux=$lux"
echo "iris_state=$(cat /sys/bus/platform/devices/aa00000.video-codec/power/runtime_status)|refs=$(cat /sys/module/qcom_iris/refcnt)"
# The journal can rotate during large traces. A zero count without early
# coverage is not evidence that boot succeeded on a fresh firmware path.
journalctl -b -k --no-pager -o short-monotonic |awk '/^\[[ ]*[0-9]+[.][0-9]+\]/ && !seen++ {split($0,a,"]");sub(/^\[[ ]*/,"",a[1]); print "journal_first_kernel_s=" a[1]}'
echo "retained_iris_firmware_misses=$(journalctl -b -k -o cat --no-pager|grep -c 'qcom-iris.*vpu20_4v.mbn failed' || :)"
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$b" ]
if [ "$mem" = adaptation-marble-mce-memory-0.1-2.aarch64 ];then
 p=$(pidof mce)
 psi=$(stat -Lc '%d:%i' "/proc/$p/root/proc/pressure/memory")
 monitors=0
 for fd in /proc/$p/fd/*;do
  [ "$(stat -Lc '%d:%i' "$fd" 2>/dev/null || :)" != "$psi" ] ||monitors=$((monitors+1))
 done
 if grep -Fq /marble-mempsi.so "/proc/$p/maps";then
   echo "psi_monitors=$monitors|state=loaded"
   [ "$monitors" -eq 2 ] || missing=$((missing+1))
 else echo "psi_monitors=$monitors|state=pending";fi
fi
echo "activation_probe=complete|unmet=$missing"
if [ "${EXPECT_LOADED:-0}" = 1 ];then [ "$missing" = 0 ];fi
