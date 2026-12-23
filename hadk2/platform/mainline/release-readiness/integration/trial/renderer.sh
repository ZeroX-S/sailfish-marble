#!/bin/sh
# Bounded identity-only query. Never connect to the display or initialize EGL.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
p=$(pidof lipstick)
[ "$p" -gt 1 ] && [ "$(stat -c %u "/proc/$p")" = 100000 ] && [ "$(cat "/proc/$p/comm")" = lipstick ]
start=$(awk '{print $22}' "/proc/$p/stat")
echo "boot=$boot|pid=$p|start=$start|kernel=$(uname -r)"
awk '$2~/x/ && $6~/libEGL_adreno[.]so$/ {vendor++} $6~/marble-turnip|libgallium|libvulkan_freedreno/ {alt++}
 END{print "adreno="vendor+0"|alternate="alt+0}' "/proc/$p/maps"
for name in libhybris-platformcommon.so.1 libhybris-common.so.1 libhybris-eglplatformcommon.so.1 libhybris-hwcomposerwindow.so.1 libEGL.so.1 libGLESv2.so.2 libhardware.so.2 libsync.so.2 libhybris/eglplatform_hwcomposer.so libhybris/eglplatform_wayland.so;do
 file=$(readlink -f "/usr/lib64/$name")
 if [ ! -f "$file" ];then echo "missing=$name";continue;fi
 case "$file" in /usr/lib64/lib*.so.*|/usr/lib64/libhybris/eglplatform_*.so) ;; *) exit 12;;esac
 id=$(stat -c %i "$file")
 device=$(stat -c %d "$file")
 dev=$(printf '%02x:%02x' "$(( (device >> 8) & 4095 ))" "$(( (device & 255) | ((device >> 12) & 4294967040) ))")
 result=$(awk -v f="$file" -v i="$id" -v d="$dev" '$2~/x/ && $6==f {if($4==d && $5==i && NF==6)good++;else bad++}
  END{if(bad)exit 1;print good+0}' "/proc/$p/maps")
 echo "library=$file|mapped=$result|digest=$(sha256sum "$file"|cut -d' ' -f1)"
done
[ "$p" = "$(pidof lipstick)" ] && [ "$start" = "$(awk '{print $22}' "/proc/$p/stat")" ]
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
