#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
pid=$(lxc-info -n android -pH)
[ "$(cat /proc/"$pid"/comm)" = init ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$pid"
for f in /usr/share/marble-halium/android.conf /run/marble-halium/android.conf /usr/bin/droid/marble-halium-start.sh /usr/bin/droid/marble-halium-mount.sh;do
 echo "file=$f";sha256sum "$f"
 findmnt -rn -o FSTYPE,TARGET --target "$f"
 awk -v p="$f" '$5==p{print "mounted=" $4 "|" $5}' /proc/self/mountinfo
done
base=/usr/share/marble-halium/android.conf
echo "bytes=$(stat -c %s "$base")"
tail -19 "$base"
cmp -n "$(stat -c %s "$base")" "$base" /run/marble-halium/android.conf && echo 'runtime_prefix=match' ||:
for u in droid-hal-init droid-hal-init-done droid-hal-early-init;do systemctl show "$u" -p FragmentPath -p DropInPaths -p ActiveState -p ExecStart |head -5;done
for f in /etc/systemd/system/*.service*/*.conf /usr/lib/systemd/system/*.service*/*.conf;do
 [ -r "$f" ] && grep -H -E 'android.conf|marble-halium-start.sh' "$f" ||:
done
/usr/libexec/marble-official/busybox timeout -k 1 7 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
for k in ro.hardware ro.boot.fstab_suffix ro.boot.hardware.platform ro.boot.hardware ro.boot.slot_suffix ro.boot.dynamic_partitions ro.product.vendor.device init.svc.vendor.boot-hal-1-2 init.svc.health-hal-2-1 init.svc.ueventd init.svc.update_engine init.svc.bootanim sys.boot_completed init.svc.hwservicemanager;do
 echo "property=$k|$(getprop "$k")"
done
for f in /vendor/etc/init/android.hardware.boot@1.2-service.rc /vendor/etc/fstab.qcom /vendor/bin/hw/android.hardware.boot@1.2-service /vendor/etc/vintf/manifest/android.hardware.boot@1.2-service.xml /system/etc/init/hw/init.rc;do
 [ -f "$f" ] && sha256sum "$f" ||:
done
for p in /system/bin/update_engine /system/bin/bootctl /system/bin/update_verifier /dev/block/bootdevice /dev/block/by-name /dev/bootdevice;do
 if [ -e "$p" ];then echo "path=$p|exists=1";else echo "path=$p|exists=0";fi
done
logcat -d -t 2400 -v monotonic 'init:I' 'hwservicemanager:I' 'libc:W' '*:S' 2>/dev/null |grep -iE '(IBootControl|boot-hal-|hardware.boot@|hardware.health@|IHealth)'|tail -14|cut -c1-210 ||:
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
