#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
for x in /run/mbl-health.* /run/mbl-bind2.* /run/marble-halium/hardware-policy /run/marble-halium/init-policy;do
 [ ! -e "$x" ] && [ ! -L "$x" ] || exit 44
done
echo "temporary_paths=0"
if grep -E '/run/(mbl-health|mbl-bind2)[.]' /proc/self/mountinfo;then exit 45;fi
echo 'temporary_mounts=0'
for p in hwservicemanager mce dsme-server sensorfwd usb_moded lipstick pulseaudio;do
 n=$(pidof "$p")
 echo "process=$p|pid=$n|start=$(awk '{print $22}' /proc/"$n"/stat)"
done
for x in binder hwbinder vndbinder;do
 stat -Lc "live=$x|node=%t:%T|mount=%d|ino=%i" "/dev/$x"
done
if pidof android.hardware.health@2.1-service >/dev/null;then exit 46;fi
echo 'health_worker=absent'
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temperature=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "failed=$(systemctl --failed --no-legend|wc -l)"
sha256sum /run/marble-halium/android.conf /usr/share/marble-halium/android.conf
/usr/libexec/marble-official/busybox timeout -k 1 6 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
for key in vendor.boot-hal-1-2 vendor.ipacm health-hal-2-1 vendor.ims_rtp_daemon vendor.qcrild vendor.qcrild2;do
 echo "observed=$key|$(getprop init.svc.$key)"
done
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
