#!/bin/sh
# No requests for HAL interfaces. Read just the two declared services and
# aggregate already-recorded logs. Never read, mount or open partitions.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
pid=$(lxc-info -n android -pH)
[ "$(cat /proc/"$pid"/comm)" = init ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$pid"
echo "image_config=$(sha256sum /usr/share/marble-halium/android.conf|cut -d' ' -f1)"
rpm -qf /usr/share/marble-halium/android.conf
rpm -V --noscripts droid-config-halium-marble ||:
echo "slot_files_mounted=$(awk '$5~/^\/dev\/block(\/|$)/{i++} END{print i+0}' "/proc/$pid/mountinfo")"
/usr/libexec/marble-official/busybox timeout -k 1 12 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
for k in ro.hardware ro.boot.hardware ro.boot.init_rc ro.build.version.sdk ro.boot.slot_suffix ro.boot.boot_devices ro.build.ab_update ro.virtual_ab.enabled;do
 echo "observed=$k|$(getprop "$k")"
done
for f in /vendor/etc/init/android.hardware.boot@1.2-service.rc /vendor/etc/init/android.hardware.health@2.1-service.rc /system/etc/init/init.disabled.rc /system/etc/init/init.halium.rc;do
 [ -r "$f" ] ||continue
 sha256sum "$f"
 case "$f" in
  /vendor/*) cat "$f";echo;;
  *) grep -iE 'boot-hal|bootctrl|boot@|health|charger|class_start' "$f" ||:;;
 esac
done
for f in /system/etc/init/hw/init.rc /system/etc/init/*.rc /vendor/etc/init/*.rc /odm/etc/init/*.rc /product/etc/init/*.rc;do
 [ -f "$f" ] || continue
 grep -nE '^(service |    (start |stop |restart |interface ))[^#]*(android.hardware.(boot|health)@|boot-hal|bootctrl|vendor.health|bootctl)' "$f"|sed "s|^|rule=$f@|"
done
for path in /dev/block /dev/block/by-name /dev/block/by-name/misc /fstab.unknown /fstab.qcom /vendor/etc/fstab.unknown /vendor/etc/fstab.qcom /vendor/etc/fstab.* /odm/etc/fstab.*;do
 if [ -e "$path" ];then echo "available=$path";else echo "absent=$path";fi
done
getprop |grep -Ei '^\[(init.svc|ro.boottime|init.svc_debug_pid)\.[a-z_0-9.-]*(boot-hal|bootctl|bootctrl|health|boot@|charger)' ||:
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
