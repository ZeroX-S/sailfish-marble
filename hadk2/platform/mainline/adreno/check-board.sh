#!/bin/sh
# Passive identity of the original KGSL and vendor userspace path on this boot.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
b=$(cat /proc/sys/kernel/random/boot_id)
[ "$b" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ] && [ "$(uname -r)" = 7.2.8 ]
echo "boot=$b|board=marble|os=5.3.0.26|kernel=7.2.8|lipstick=$(pidof lipstick)|pulse=$(pidof pulseaudio)|guest=$(lxc-info -n android -pH)"
kg=/sys/class/kgsl/kgsl-3d0
tree=/proc/device-tree/soc@0/gpu@3d00000
echo "kgsl=$(cat "$kg/gpu_model")|power=$(cat "$kg/device/power/runtime_status")|chipid=$(od -An -tx1 "$tree/qcom,chipid"|tr -d ' \n')"
for n in compatible qcom,gpu-model qcom,min-access-length qcom,ubwc-mode qcom,no-nap qcom,vk-device-id nvmem-cell-names;do
 if [ -e "$tree/$n" ];then
   echo "dt=$n|hex=$(od -An -tx1 -v "$tree/$n"|tr -d ' \n')"
 else echo "dt=$n|absent";fi
done
rpm -q --qf 'package=%{NEVRA}|%{SHA1HEADER}\n' libhybris libhybris-libEGL libhybris-libGLESv2 adaptation-marble-egl-subdriver adaptation-marble-native-aw88263s
rpm -V --noscripts libhybris libhybris-libEGL libhybris-libGLESv2 adaptation-marble-egl-subdriver
for p in /usr/lib64/libEGL.so.1 /usr/lib64/libGLESv2.so.2 /usr/lib64/libhybris-common.so.1 /usr/lib64/libhybris-platformcommon.so.1.0.0 /vendor/lib64/egl/libEGL_adreno.so /vendor/lib64/egl/libGLESv2_adreno.so /vendor/lib64/egl/eglSubDriverAndroid.so;do
 taskset -c 0 nice -n 19 sha256sum "$p"
done
if command -v readelf >/dev/null;then
 readelf -Ws /usr/lib64/libhybris-common.so.1|grep ' hybris_set_hook_callback$' ||:
fi
awk '$2~/x/&&$6~/libEGL_adreno|libGLESv2_adreno|libhybris\/eglplatform|libhwcomposer[.]so|eglSubDriverAndroid|libvulkan_freedreno|libgallium/ {print "lipstick=" $6}' /proc/"$(pidof lipstick)"/maps|sort -u
awk '/^MemAvailable:/{print "mem_kib=" $2}' /proc/meminfo
for p in /run/marble-alscc.* /run/marble-gpu.* /sys/kernel/tracing/instances/marble-gpu.* /run/marble-wave11e-probe.*;do
 [ ! -e "$p" ] && [ ! -L "$p" ] || exit 14
done
echo "temp_dc=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|faults=$(cat "$kg/gpufaults")|pagefaults=$(tail -1 "$kg/pagefaults")"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
