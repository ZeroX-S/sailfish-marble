#!/bin/sh
# Only inspect public configuration names embedded in the shipped EGL stack.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
b=$(cat /proc/sys/kernel/random/boot_id)
[ "$b" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
echo "boot=$b"
for item in egl/libGLESv2_adreno.so egl/libEGL_adreno.so libadreno_utils.so libgsl.so;do
 name=/vendor/lib64/$item
 echo "component=$item"
 taskset -c 0 nice -n 19 sha256sum "$name"
 "$bb" timeout -k 1 5 taskset -c 0 nice -n 19 "$bb" strings "$name" |
 taskset -c 0 nice -n 19 awk 'length($0)<92&&$0~/^[a-zA-Z0-9_./%-]+$/&&tolower($0)~/(^debug[.]|^vendor[.]|^persist[.]|adrenoconfig|adreno.*[.]txt|^gl[a-z]*[.]cfg|^qgl[.]|sysmem|gmem|binning|bypassmode|ccumode|bvthread|brthread|ccthread|commandbuffer|renderingmode|binningpass|concurrentbin|bintile|dualthread|dualpipe|dualfront|dualtile|directmode|vscbin|renderpass|hwbin|tilemode|tilebased|rastermode|renderingpath)/{print}' |head -110
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
