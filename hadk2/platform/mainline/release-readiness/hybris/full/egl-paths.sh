#!/bin/sh
# Restrict reads to static platform libraries and their mapped basenames.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
for d in /vendor/lib64 /odm/lib64 /system/lib64 /usr/libexec/droid-hybris/system/lib64 /vendor/lib /system/lib;do
 [ -d "$d" ] || continue
 echo "dir=$d"
 find "$d" -maxdepth 3 \( -iname '*egl*driver*' -o -iname '*egl*.so' -o -iname '*libgLES*v2*so' \) |sort|head -24
done
for f in /vendor/lib64/egl/*.so /vendor/lib64/libadreno*.so /system/lib64/libEGL.so;do
 [ -f "$f" ] || continue
 if grep -qF 'eglSubDriverAndroid.so' "$f";then echo "ref=$f";sha256sum "$f";fi
done
pid=$(pidof lipstick)
echo "lipstick=$pid"
awk '$2~/x/ && $6~/([Ee][Gg][Ll]|[Gg][Ll][Ee][Ss]|adreno)/{print "live=" $6}' /proc/$pid/maps|sort -u
echo end=$(cat /proc/sys/kernel/random/boot_id)
