#!/bin/sh
# Identify the actual process mappings independently of the installed RPM.
# No camera, media session or sensor is started.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
boot=$(cat /proc/sys/kernel/random/boot_id)
printf 'boot=%s\n' "$boot"
systemctl is-active --quiet marble-halium-camera.service
rpm -V adaptation-marble-native-camera-hal adaptation-marble-halium-camera
pkg=$(rpm -q adaptation-marble-native-camera-hal)
file=/usr/libexec/marble-native-camera-hal/runtime/lib64/libcamera.so
disk=$(sha256sum "$file"|cut -d' ' -f1)
provider=0;isp=0
running=
for comm in /proc/[0-9]*/comm; do
 name=$(cat "$comm" 2>/dev/null) || continue
 case "$name" in
  vendor.qti.came|softisp_ipa_pro)
   p=${comm%/comm}
   # Match only the private copy in the provider's namespace. Require that
   # its inode is the mapped inode. A replaced/deleted mapping is ambiguous.
   mapped=$(awk '$6 ~ /^\/dev\/\.marble-camera3\.[a-zA-Z0-9]+\/lib64\/libcamera.so$/ {print $5, $6;exit}' "$p/maps")
   [ -n "$mapped" ] || continue
   inode=${mapped%% *}
   path=$p/root${mapped#* }
   [ "$(stat -c %i "$path")" = "$inode" ]
   hash=$(sha256sum "$path" |cut -d' ' -f1)
   [ -z "$running" ] || [ "$hash" = "$running" ]
   running=$hash
   if [ "$name" = vendor.qti.came ];then provider=$((provider+1));else isp=$((isp+1));fi ;;
 esac
done
[ "$provider" = 1 ] && [ "$isp" -ge 1 ] || exit 1
printf 'installed=%s|disk=%s\nprovider_count=%s|isp_count=%s|running=%s\n' "$pkg" "$disk" "$provider" "$isp" "$running"
for n in 3-0010 3-001a 4-000c 4-0010;do
 echo "power=$n|$(cat "/sys/bus/i2c/devices/$n/power/runtime_status")"
done
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
if [ "$disk" = "$running" ];then echo camera_runtime=matches;else echo camera_runtime=activation_pending;fi
