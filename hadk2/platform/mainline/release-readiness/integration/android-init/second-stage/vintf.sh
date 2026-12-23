#!/bin/sh
set -eu
[ "$(lxc-info -n android -pH)" = 1445 ]
[ "$(awk '{print $22}' /proc/1445/stat)" = 1426 ]
[ "$(readlink /proc/1445/exe)" = /system/bin/init ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|container=1445"
cd /proc/1445/root
for k in vendor/etc/vintf vendor/etc/vintf/manifest*.xml vendor/manifest.xml vendor/etc/vintf/manifest/android.hardware.health@2.1.xml vendor/odm/etc/vintf/manifest*.xml vendor/odm/etc/vintf/manifest odm/etc/vintf system/etc/vintf/manifest.xml;do
 if [ -e "$k" ] || [ -L "$k" ];then ls -ld "$k";if [ -f "$k" ] && [ ! -L "$k" ];then sha256sum "$k";fi;fi
done
awk '$5~/vintf|manifest.xml$/{print $5,$6}' /proc/1445/mountinfo |head -14
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 6 lxc-attach -n android -- /system/bin/sh -ec '
for key in ro.boot.product.hardware.sku ro.boot.product.vendor.sku ro.product.vendor.device ro.product.first_api_level ro.vendor.api_level ro.board.first_api_level ro.vndk.version ro.hardware ro.boot.hardware ro.boot.fstab_suffix ro.vendor.build.version.sdk hwservicemanager.ready;do
 v=$(getprop "$key")
 echo "vintf_selector=$key|$v"
done
'
