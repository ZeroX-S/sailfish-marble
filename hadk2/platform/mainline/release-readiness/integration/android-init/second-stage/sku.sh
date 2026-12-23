#!/bin/sh
set -eu
[ "$(lxc-info -n android -pH)" = 1445 ]
[ "$(awk '{print $22}' /proc/1445/stat)" = 1426 ]
[ "$(readlink /proc/1445/exe)" = /system/bin/init ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|container=1445"
cd /proc/1445/root
for f in /proc/cmdline proc/cmdline /proc/bootconfig proc/bootconfig;do
 if [ -e "$f" ];then
 echo "where=$f";grep -Eo 'androidboot\.product\.(hardware|vendor)\.sku[ ="]+[[:alnum:]]+' "$f" ||:
 fi
done
for f in init.environ.rc system/etc/prop.halium system/build.prop vendor/build.prop system/etc/init/*.rc vendor/etc/init/*.rc;do
 grep -EH '^(    setprop |on property:|)(ro\.)?boot\.product\.(hardware|vendor)\.sku' "$f" ||:
done
ls -ld odm vendor/odm
sha256sum odm/etc/vintf/manifest_marble.xml vendor/etc/vintf/manifest_ukee.xml vendor/etc/vintf/manifest/android.hardware.health@2.1.xml vendor/etc/vintf/manifest/c2_manifest_vendor*.xml
for p in /etc/marble-halium/codec2-software/vendor*.xml;do sha256sum "$p";done
grep -E '^(lxc.mount.entry.*(cmdline|bootconfig|prop.halium)|lxc.environment.*sku)' /run/marble-halium/android.conf ||:
echo "bl=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
