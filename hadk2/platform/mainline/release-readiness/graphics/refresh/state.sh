#!/bin/sh
# Display metadata only. Do not connect to the DRM device, HAL or UI.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)|os=5.3.0.26"
date -u +%FT%TZ
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 3 ssu status |grep -E 'Device model|Release|Domain' ||:
for proc in lipstick mce pulseaudio dsme-server sensorfwd;do
 pid=$(pidof "$proc")
 echo "process=$proc|pid=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)"
done
bl=/sys/class/backlight/ae94000.dsi.0
echo "initial=$(cat "$bl/bl_power")|brightness=$(cat "$bl/brightness")|max=$(cat "$bl/max_brightness")"
rpm -q --qf 'installed=%{NEVRA}|%{SHA1HEADER}\n' qt5-qpa-hwcomposer-plugin lipstick-qt5 mce libhybris adaptation-marble-native-aw88263s
rpm -V --noscripts qt5-qpa-hwcomposer-plugin
sha256sum /usr/lib64/qt5/plugins/platforms/libhwcomposer.so
for path in /sys/class/drm/card*-DSI-*;do
 [ -d "$path" ] ||continue
 key=${path##*/}
 echo "connector=$key"
 for attr in status enabled dpms connector_id;do
   if [ -r "$path/$attr" ];then echo "$attr=$(cat "$path/$attr")";fi
 done
 awk '{print "mode=" $0}' "$path/modes"
done
for node in /sys/bus/mipi-dsi/devices/*;do
 [ -d "$node" ] ||continue
 echo "dsi=${node##*/}|driver=$(basename "$(readlink "$node/driver")")"
 if [ -f "$node/of_node/compatible" ];then echo "panel=$(tr '\000' ',' < "$node/of_node/compatible")";fi
 [ ! -f "$node/modalias" ] || echo "alias=$(cat "$node/modalias")"
done
for f in /sys/kernel/debug/dri/*/state;do
 [ -r "$f" ] ||continue
 echo "drm_state=${f%/state}"
 "$bb" timeout -k 1 3 cat "$f" |awk '
 /^crtc\[/ { crtc=1;next }
 /^connector\[|^plane\[/ { crtc=0 }
 crtc && $1~/^(enable=|active=|mode_changed=|active_changed=|mode:)/{print "crtc_"substr($0,1,164)}'
done
"$bb" timeout -k 1 5 journalctl -b -k -o cat --no-pager |awk '
 tolower($0)~/dsi|panel|sde|drm/ && tolower($0)~/timing|refresh|mode set|dfps|vblank|underrun|underflow|timeout/ { n++ }
 tolower($0)~/kgsl/ && tolower($0)~/ahb/ {a++}
 END {print "retained_display_lines="n+0"|ahb="a+0}'
echo "socket=$(stat -c %d:%i /run/display/wayland-0)|failed=$(systemctl --failed --no-legend|wc -l)"
echo "final=$(cat "$bl/bl_power")|brightness=$(cat "$bl/brightness")|gpu=$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
