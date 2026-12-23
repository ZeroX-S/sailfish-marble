#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
owner(){ runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"; }
for p in sensorfwd pulseaudio lipstick jolla-camera maliit-server timed;do echo "$p=$(pidof "$p" || echo inactive)";done
echo date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)
echo rpm_count=$(rpm -qa|wc -l)
echo rpm_names=$(rpm -qa --qf '%{NAME}\n'|sort -u|wc -l)
rpm -q adaptation-marble-native-aw88263s adaptation-marble-native-camera-hal adaptation-marble-pinyin-compat adaptation-marble-boot-history
rpm -V --noscripts adaptation-marble-native-aw88263s adaptation-marble-volume-keys adaptation-marble-halium-audio adaptation-marble-halium-voicecall
cat /sys/module/snd_soc_aw88261/version /sys/module/snd_soc_aw88261/parameters/marble_top_legacy
for f in /proc/asound/card0/pcm*/sub*/status;do printf '%s=' "$f";head -1 "$f";done
for m in /sys/fs/ext4/*/errors_count;do echo "$m=$(cat "$m")";done
for unit in ofono.service sensorfwd.service marble-halium-sensor-hal.service connman.service bluetooth.service mce.service marble-halium-camera.service;do
 printf '%s: ' "$unit";systemctl show "$unit" -p ActiveState -p NRestarts|tr '\n' '|';echo
done
echo "system_failed=$(systemctl --failed --no-legend --no-pager|wc -l)"
owner systemctl --user --failed --no-legend --no-pager |awk '{print $1,$2,$3,$4}'|head -10
owner systemctl --user list-units --all --no-pager --no-legend|grep -iE 'timed|clock|time-alarm|maliit-server.service'|head -9 || :
rpm -qa |grep -i 'timed\|time-daemon\|time-service' |head -10 || :
[ ! -S /dev/iphb ] || echo iphb=socket
grep -i 'iphb' /proc/net/unix|awk '{print $NF}'|sort -u |head -3
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
for f in /sys/class/net/wlan0/operstate /sys/power/suspend_stats/success /sys/power/suspend_stats/fail /sys/class/power_supply/qcom-battmgr-bat/temp;do echo "$f=$(cat "$f")";done
printf 'top_flag=';cat /sys/module/snd_soc_aw88261/parameters/marble_top_legacy
/usr/libexec/marble-official/ab/marble-ab-mark-successful --check
