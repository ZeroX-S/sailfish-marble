#!/bin/sh
# Read-only, output excludes phone numbers, SSID, contacts and media content.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
[ "$(id -u)" = 0 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "daily_boot=$boot"
bb=/usr/libexec/marble-official/busybox
call() { busctl --system --no-pager --auto-start=no --timeout=3 call "$@"; }
owner() { "$bb" timeout -k 1 5 runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"; }
rpm -q adaptation-marble-native-camera-hal adaptation-marble-native-camera-focus adaptation-marble-boot-feedback adaptation-marble-kgsl-ready adaptation-marble-native-aw88263s adaptation-marble-volume-keys pulseaudio-modules-nemo-parameters
rpm -V adaptation-marble-native-camera-hal adaptation-marble-native-camera-focus adaptation-marble-boot-feedback adaptation-marble-kgsl-ready adaptation-marble-native-aw88263s adaptation-marble-volume-keys pulseaudio-modules-nemo-parameters adaptation-marble-startup-readiness adaptation-marble-halium-official-std adaptation-marble-pinyin-compat adaptation-marble-http1-compat adaptation-marble-hardware-capabilities
echo "verified_packages=12"
for u in marble-halium-hwc2-prepare.service marble-halium-hwc2-session.service droid-hal-init.service mce.service dsme.service marble-halium-battery.service marble-halium-audio-prepare.service marble-halium-camera.service marble-halium-sensor-prepare.service sensorfwd.service marble-official-ims.service ofono.service connman.service bluetooth.service usb-moded.service sailfish-fpd.service sshd.socket;do
 result=$(systemctl is-active "$u" || :)
 echo "unit=$u|state=$result"
done
for m in get_battery_level get_battery_status get_charger_state get_display_status get_keypad_input_policy;do
 printf 'mce=%s|' "$m"
 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$m" || echo unavailable
done
for d in /sys/class/power_supply/*;do
 [ -r "$d/type" ] || continue
 printf 'supply=%s|type=%s' "$(basename "$d")" "$(cat "$d/type")"
 for f in status capacity online;do
  [ ! -r "$d/$f" ] || printf '|%s=%s' "$f" "$(cat "$d/$f")"
 done
 echo
done
for d in /sys/devices/system/cpu/cpufreq/policy*;do
 [ -r "$d/scaling_governor" ] ||continue
 echo "cpu=$(basename "$d")|governor=$(cat "$d/scaling_governor")|floor=$(cat "$d/scaling_min_freq")|ceiling=$(cat "$d/scaling_max_freq")"
done
echo "thermal_zones=$(find /sys/class/thermal/ -name 'thermal_zone*' | wc -l)"
for f in /sys/power/mem_sleep /sys/power/suspend_stats/success /sys/power/suspend_stats/fail /sys/class/backlight/ae94000.dsi.0/bl_power;do
 [ ! -r "$f" ] || echo "$f=$(cat "$f")"
done
for f in /sys/fs/ext4/*/errors_count;do echo "$f=$(cat "$f")";done
findmnt -nr -o TARGET,FSTYPE,SIZE,AVAIL --mountpoint /
findmnt -nr -o TARGET,FSTYPE,SIZE,AVAIL --mountpoint /home || :
awk '/^MemTotal:/{print "ram_kb="$2}' /proc/meminfo
for sim in /ril_0 /ril_1;do
 for api in SimManager NetworkRegistration ConnectionManager;do
  if row=$(call org.ofono "$sim" "org.ofono.$api" GetProperties 2>/dev/null);then
    printf 'cell=%s|api=%s|' "$sim" "$api"
    printf '%s\n' "$row" | grep -Eo '"(Present|Attached|RoamingAllowed|Powered|Status|Technology|Strength)" ([a-z] )?("[a-z0-9_-]+"|true|false|[0-9]+)' |tr '\n' '|';echo
  else echo "cell=$sim|api=$api|state=unavailable";fi
 done
done
for chip in 4-000c 4-0010;do
 [ ! -f /sys/bus/i2c/devices/$chip/power/runtime_status ] || echo "camera=$chip|$(cat /sys/bus/i2c/devices/$chip/power/runtime_status)"
done
for name in voldown volup;do
 dev=$(readlink -f "/dev/input/marble-$name" || :)
 if [ -c "$dev" ];then
   echo "key=$name|node=$dev|reader=$(fuser "$dev" 2>&1 || :)"
 fi
done
p=$(pidof lipstick)
echo "lipstick=$p"
tr '\000' '\n' < /proc/$p/environ |grep -E '^(QT_QPA_GENERIC_PLUGINS|QT_QPA_EVDEV_(KEYBOARD|TOUCHSCREEN)_PARAMETERS)='
owner pactl list short modules |awk '$2 ~ /mainvolume|marble-|meego-|restore|match|alsa-card/ {print "pa_module="$2}'
owner pactl list short sinks
owner pactl list short sources
for type in sink-inputs source-outputs;do
 rows=$(owner pactl list short "$type")
 printf '%s=%s\n' "$type" "$(printf '%s' "$rows" |grep -c . || :)"
done
/usr/libexec/marble-official/ab/marble-ab-mark-successful --check
if [ -r /run/marble-boot-feedback-result ]; then cat /run/marble-boot-feedback-result;fi
[ "$boot" = "$(cat /proc/sys/kernel/random/boot_id)" ]
echo 'daily_readiness=collected|hardware_actions=0|ui_verdict=not-tested'
