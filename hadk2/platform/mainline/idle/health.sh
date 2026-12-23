#!/bin/sh
# Read-only survey. Check the process views separately from files on disk.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)|android=$(lxc-info -n android -pH)"
packages='libhybris libhybris-libEGL libhybris-libGLESv2 libhybris-libhardware libhybris-libsync libhybris-libwayland-egl adaptation-marble-sensorfw-als adaptation-marble-sensor-inventory adaptation-marble-egl-subdriver adaptation-marble-ims-events'
rpm -V --noscripts $packages
rpm -q --qf 'package=%{NEVRA}|%{SHA1HEADER}\n' $packages
echo "counts=$(rpm -qa|wc -l)|unique=$(rpm -qa --qf '%{NAME}\n'|sort -u|wc -l)|fingerprint=$(rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum|cut -c1-64)"
for name in mce sensorfwd dsme-server lipstick pulseaudio usb_moded;do
 pid=$(pidof "$name")
 echo "service=$name|pid=$pid|ticks=$(awk '{print $22}' "/proc/$pid/stat")"
done
t=/usr/lib64/libhybris-platformcommon.so.1.0.0
awk -v n="$(stat -c %i "$t")" -v f="$t" '$2~/x/&&$6==f{print "live_platform=" $5 "|disk_platform=" n "|same=" ($5==n?1:0)}
$2~/x/&&$6~/libEGL_adreno|GLESv2_adreno|libhwcomposer|eglSubDriverAndroid|libhybris\/eglplatform_hwcomposer|libgallium|libvulkan_freedreno/ { print "mapped="$6 }' /proc/"$(pidof lipstick)"/maps
sha256sum "$t" "/proc/$(pidof mce)/exe" "/proc/$(pidof sensorfwd)/root/usr/lib64/sensord-qt5/libalssensor-qt5.so"
[ ! -e /usr/libexec/marble-turnip ]
echo "alternate_renderer_installed=no"
echo "sensor_features=$(ssu-sysinfo -f |wc -l)|light=$(ssu-sysinfo -f|grep -cx Feature_LightSensor)"
busctl --system --timeout=2 --auto-start=no call com.nokia.SensorService /SensorManager local.SensorManager availableSensorPlugins
for k in als_enabled als_autobrightness display_brightness;do
 echo "$k=$(busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_config o "/system/osso/dsm/display/$k")"
done
for u in sensorfwd mce marble-halium-modem marble-halium-sensor-hal marble-ims-ipv6-policy marble-official-ims ofono connman marble-halium-camera;do
 echo "provider=$u|$(systemctl show "$u.service" -p MainPID -p NRestarts -p ActiveState |tr '\n' '|')"
done
policy=$(systemctl show marble-ims-ipv6-policy -p MainPID --value)
tr '\000' '\n' < /proc/"$policy"/cmdline |awk '/\/ims-ipv6-policy[.]sh$/{s++} /\/ims-ipv6-events$/{e++}END{print "ims_poller="s+0"|ims_events="e+0}'
echo "media_alias=$(readlink /media/sdcard)|route=$(ip -6 route show table all proto 242|wc -l)|rule=$(ip -o -6 rule show |grep -c 'proto 242' ||:)"
[ ! -e /etc/oneshot.d/0/late/udisks2-symlink-mount-path ] && [ ! -L /etc/oneshot.d/0/late/udisks2-symlink-mount-path ] ||exit 11
for v in /run/mbl-adreno.* /run/mbl-vendor.* /run/marble-alscc.* /run/marble-als-session.* /run/mbl-channels.* /run/marble-gpu.* /run/mbl-panel.* /sys/kernel/debug/tracing/instances/marble-gpu.* /sys/kernel/debug/tracing/instances/mbl-panel.*;do
 [ ! -e "$v" ] && [ ! -L "$v" ] ||exit 13
done
echo "temporary=0|failed_units=$(systemctl --no-legend --failed|wc -l)|bl_power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|gpu=$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)|deep_success=$(cat /sys/power/suspend_stats/success)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
