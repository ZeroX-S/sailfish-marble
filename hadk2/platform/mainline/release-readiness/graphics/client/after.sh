#!/bin/sh
set -eu
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
[ "$(uname -r)" = 7.2.8 ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
bb=/usr/libexec/marble-official/busybox
for path in /run/marble-gpu.* /run/marble-wave11e-probe.* /run/marble-alscc.* /run/mbl-proto.* /run/mbl-calc.* /usr/libexec/marble-turnip /sys/kernel/debug/tracing/instances/marble-gpu.* /sys/kernel/tracing/instances/marble-gpu.*;do
 [ ! -e "$path" ] && [ ! -L "$path" ] ||exit 12
done
echo "cleanup=confirmed|temporary_files=0|instances=0"
[ "$(stat -c %d:%i /run/display/wayland-0)" = 27:5340 ]
echo 'display_socket=unchanged'
rpm -q --qf 'package=%{NEVRA}|%{SHA1HEADER}\n' jolla-calculator qt5-qtwayland-wayland_egl libhybris wayland
rpm -V --noscripts jolla-calculator libhybris libhybris-libEGL libhybris-libGLESv2 libhybris-libhardware libhybris-libsync libhybris-libwayland-egl adaptation-marble-native-aw88263s
if rpm -q adaptation-marble-private-turnip;then exit 14;fi
sha256sum /usr/bin/jolla-calculator /usr/share/jolla-calculator/calculator.qml /usr/share/jolla-calculator/pages/CalculatorPage.qml /usr/lib64/qt5/qml/Sailfish/Calculator/libsailfishcalculatorplugin.so
for p in /usr/share/qt5/translations /usr/share/translations /etc/xdg/QtProject /etc/xdg/qt5 /etc/xdg/sailfish /etc/dconf/db /etc/deviceinfo /etc/sailfish /etc/fonts /dev/kgsl-3d0 /dev/dma_heap /dev/ion /sys/class/kgsl;do
 if [ -e "$p" ];then stat -c 'path=%n|%F|%u:%g:%a' "$p";fi
done
for proc in lipstick mce pulseaudio sensorfwd dsme-server;do
 p=$(pidof "$proc")
 echo "process=$proc|pid=$p|start=$(awk '{print $22}' "/proc/$p/stat")|uid=$(stat -c %u "/proc/$p")"
done
awk '$2~/x/ && $6~/libEGL_adreno.so$/{vendor++} $6~/marble-turnip|libgallium|libvulkan_freedreno/{alt++} END{print "vendor="vendor+0"|private="alt+0;exit !(vendor&&!alt)}' /proc/14607/maps
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|battery=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "gpu=$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)"
echo "faults=$(cat /sys/class/kgsl/kgsl-3d0/gpufaults)"
echo "failed=$(systemctl --failed --no-legend |wc -l)"
"$bb" timeout -k 1 7 taskset -c 0 nice -n 19 journalctl --no-pager -b -k -o short-monotonic |awk '
/^\[[ ]*[0-9]+[.][0-9]+\]/{
 split($0,a,"]");sub(/^\[[ ]*/,"",a[1]);if(!n++)first=a[1];last=a[1]
 if(tolower($0)~/kgsl/ && tolower($0)~/ahb/){ahb++;final=a[1]}
} END {print "journal="n"|first="first"|last="last"|ahb="ahb+0"|last_ahb="final}'
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
