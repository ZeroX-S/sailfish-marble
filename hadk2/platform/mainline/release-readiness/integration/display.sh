#!/bin/sh
# Only device theme and lens labels. No personal settings or media.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
for p in /etc/dconf/db/vendor.d/90-marble-screen /etc/dconf/db/vendor.d/91-marble-camera-labels;do
 rpm -qf "$p"; sha256sum "$p"
done
stat -c 'mtime=%Y %n' /etc/dconf/db/vendor /etc/dconf/db/vendor.d
printf 'lipstick=';pidof lipstick
for key in /desktop/sailfish/silica/theme_pixel_ratio /desktop/sailfish/silica/theme_icon_subdir /desktop/sailfish/silica/cutouts /desktop/sailfish/silica/rounded_corners /apps/jolla-camera/backCameraLabels;do
 value=$(/usr/libexec/marble-official/busybox timeout 4 runuser -u defaultuser -- env -i LC_ALL=C PATH=/usr/bin:/bin HOME=/home/defaultuser XDG_RUNTIME_DIR=/run/user/100000 dconf read "$key")
 echo "defaultuser|$key|$value"
done
echo end=$(cat /proc/sys/kernel/random/boot_id)
