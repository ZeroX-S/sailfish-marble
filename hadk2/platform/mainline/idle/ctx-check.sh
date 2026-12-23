#!/bin/sh
# Check the identity of the two existing contexts without opening the client.
set -eu
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
k=/sys/kernel/debug/kgsl/kgsl-3d0/ctx
for n in 2 12 14;do
 p=$(head -1 "$k/$n" |sed -n 's/.*process: .* (\([0-9][0-9]*\)) tid: .*/\1/p')
 exe=$(readlink "/proc/$p/exe")
 case "$exe" in /usr/bin/harbour-audio-diagnostic|/usr/bin/lipstick) ;;*)echo 'owner=changed';exit 12;;esac
 echo "ctx=$n|rpm=$(rpm -qf --qf '%{NEVRA}' "$exe")|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
 if [ "$n" = 12 ];then
  sha256sum "$exe" /proc/"$p"/exe
  awk '$2~/x/&&$6~/libQt5Quick[.]so[.]5|libmarblecoveralpha|libqwayland-|libGLESv2_adreno|libEGL_adreno|libGLESv2[.]so/ {print $6}' /proc/"$p"/maps|sort -u
  tr '\000' '\n' </proc/"$p"/environ|grep -E '^(QT_QPA_GENERIC_PLUGINS|QSG_RENDER_LOOP|QT_QPA_PLATFORM|QT_WAYLAND_CLIENT_BUFFER_INTEGRATION)='|head -4
 fi
done
rpm -qf /usr/lib64/qt5/plugins/generic/libmarblecoveralpha.so
rpm -V --noscripts harbour-audio-diagnostic adaptation-marble-native-aw88263s
echo "pm=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|gpu=$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)"
