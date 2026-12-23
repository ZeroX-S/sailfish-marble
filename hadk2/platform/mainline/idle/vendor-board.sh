#!/bin/sh
# Compare graphics assets with their packaged copies without calling EGL.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
p=$(pidof lipstick)
guest=$(lxc-info -n android -pH)
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lipstick=$p|android=$guest"
f=/proc/device-tree/soc@0/gpu@3d00000
for name in compatible qcom,gpu-model;do [ ! -e "$f/$name" ] || { printf "$name=";tr '\000' '|' <"$f/$name";echo; };done
echo "chipid=$(od -An -tx1 "$f/qcom,chipid"|tr -d ' ')"
for n in gpu_model gpu_available_frequencies;do echo "$n=$(cat "/sys/class/kgsl/kgsl-3d0/$n")";done
for f in /lib/firmware/a730_sqe.fw /lib/firmware/gmu_gen70000.bin /lib/firmware/a730_zap.mdt /lib/firmware/a730_zap.b0? /lib/firmware/qcom/a730_sqe.fw;do
 [ ! -r "$f" ] ||sha256sum "$f"
done
for f in /vendor/firmware/a730_sqe.fw /vendor/firmware/gmu_gen70000.bin /vendor/firmware/a730_zap.mdt /vendor/firmware/a730_zap.b0? /vendor/lib64/egl/eglSubDriverAndroid.so /vendor/lib64/egl/libEGL_adreno.so /vendor/lib64/egl/libGLESv2_adreno.so /vendor/lib64/hw/vulkan.adreno.so;do
 a=/proc/$guest/root$f
 if [ -r "$f" ] && [ -r "$a" ];then
  if [ "$(stat -Lc %d:%i "$f")" = "$(stat -Lc %d:%i "$a")" ];then same=inode;else same=different;if cmp -s "$f" "$a";then same=content;fi;fi
  echo "vendor=$f|sha=$(sha256sum "$f"|cut -c1-64)|guest=$same"
 fi
done
for n in /vendor/etc/*adreno* /vendor/etc/*[Gg][Pp][Uu]* /vendor/etc/egl/* /system/etc/egl/*;do
 [ ! -f "$n" ]||echo "config=$n"
done
for n in /vendor/build.prop /proc/"$guest"/root/vendor/build.prop /system/build.prop /proc/"$guest"/root/system/build.prop;do
 if [ -f "$n" ];then
  echo "build=$n"
  grep -E '^(ro[.]board[.]platform|ro[.]hardware[.]egl|ro[.]hardware[.]vulkan|ro[.]soc[.]model|ro[.]product[.]vendor[.]device|vendor[.]gralloc[.][a-z_]+)=' "$n" |head -14
 fi
done
awk '$2~/x/&&$6~/libEGL_adreno|libGLESv2_adreno|libhybris\/eglplatform|libhwcomposer[.]so|eglSubDriverAndroid|libvulkan_freedreno|libgallium/ {print "lipstick=" $6}' /proc/"$p"/maps|sort -u
echo "power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|gpu=$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
