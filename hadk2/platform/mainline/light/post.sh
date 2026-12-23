#!/bin/sh
# Read-only post-install and live process checks.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)"
for pkg in mce qt5-qtsensors qt5-qtsensors-plugin-sensorfw adaptation-marble-sensorfw-als adaptation-marble-sensor-inventory adaptation-marble-mce-memory sensorfw-qt5 hybris-libsensorfw-qt5-binder libhybris adaptation-marble-egl-subdriver;do
 rpm -q --qf 'installed=%{NEVRA}|%{SHA1HEADER}\n' "$pkg"
 rpm -V --noscripts "$pkg"
done
if rpm -q adaptation-marble-mce-display >/dev/null;then echo display=installed;else echo display=not-installed;fi
echo "fingerprint=$(rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' |sort|sha256sum|cut -c1-64)"
echo "level=$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_config o /system/osso/dsm/display/display_brightness)"
echo "override=$(busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor standbyOverride)"
for name in mce sensorfwd lipstick dsme-server pulseaudio usb_moded;do
 p=$(pidof "$name")
 echo "identity=$name|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
done
for n in mce sensorfwd;do
 p=$(pidof "$n")
 echo "service=$n|$(systemctl show "$n" -p MainPID -p ActiveState -p Result -p NRestarts -p NeedDaemonReload|tr '\n' '|')"
 sha256sum /proc/"$p"/exe
 awk '$2~/x/&&$6~/libalssensor-qt5[.]so|\/mce\/modules\/display[.]so|marble-mempsi/{print "in_use="$5"|"$6}' /proc/"$p"/maps
done
for k in /usr/libexec/marble-official /usr/libexec/marble-halium-sensors /usr/share/marble-halium/sensors /etc/systemd/system;do
 [ ! -d "$k" ] ||find "$k" -type f -size -250k \( -name '*.conf' -o -name '*.service' -o -name '*.sh' -o -name 'start*' -o -name 'SHA256SUMS' -o -name '*.sha256' -o -name 'assert*' \) -exec grep -lE 'a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820|qt5-qtsensors-plugin-sensorfw-5|libqtsensors_sensorfw.so' {} + |sed 's/^/startup_pin=/'|head -10
done
for j in /run/marble-als-session.* /run/marble-alscc.* /run/marble-lux.* /run/mbl-panel.* /sys/kernel/debug/tracing/instances/mbldsi_*;do
 [ ! -e "$j" ] && [ ! -L "$j" ] ||exit 22
done
echo "remaining=0|failed=$(systemctl --no-legend --failed|wc -l)|power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|gpu=$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)|slpi=$(cat /sys/class/remoteproc/remoteproc0/state)|suspend=$(cat /sys/power/suspend_stats/success)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
