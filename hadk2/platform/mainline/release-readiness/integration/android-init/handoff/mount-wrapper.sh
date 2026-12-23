#!/bin/sh
# For a stopped private parser name. Do not create or launch any LXC instance.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
bb=/usr/libexec/marble-official/busybox
g=$(lxc-info -n android -pH)
[ "$g" = 1445 ] && [ "$(cat "/proc/$g/comm")" = init ] ||exit 11
for f in /run/mbl-bind2.* /run/mbl-health.* /run/marble-halium/hardware-policy /run/marble-alscc.*;do
 [ ! -e "$f" ] && [ ! -L "$f" ] ||exit 12
done
echo "ARCHIVE_SHA  $PROBE"|sha256sum -c -
state(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
 sha256sum /usr/share/marble-halium/android.conf /run/marble-halium/android.conf /etc/marble-halium/codec2-software/android.conf
 for proc in mce dsme-server lipstick pulseaudio sensorfwd hwservicemanager usb_moded;do
  pid=$(pidof "$proc")
  echo "process=$proc|pid=$pid|start=$(awk '{print $22}' "/proc/$pid/stat")"
 done
 for unit in droid-hal-init marble-halium-camera marble-official-gnss marble-halium-sensor-hal marble-halium-modem marble-halium-hwc2-session marble-halium-audio-prepare;do
  echo "owner=$unit|$(systemctl show "$unit" -p MainPID -p ActiveState -p NRestarts|tr '\n' '|')"
 done
 echo "display=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|errors=$(systemctl --failed --no-legend|wc -l)"
}
before=$(state);echo "$before"
work=$(mktemp -d /run/mbl-bind2.XXXXXXXX)
case "$work" in /run/mbl-bind2.????????) ;;*)exit 13;;esac
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 [ ! -e "$work/lab/mirror" ] ||exit 74
 rm -rf -- "$work" ||rc=75
 after=$(state) ||rc=76
 echo "$after"
 [ "$before" = "$after" ] ||rc=77
 [ ! -e "$work" ] && [ ! -e /run/marble-halium/hardware-policy ] ||rc=78
 echo "cleanup=$rc|guest_started=0|host_config_changed=0"
 exit "$rc"
}
trap finish EXIT
trap 'exit 90' HUP INT TERM
cd "$work"
echo "run=$(basename "$work")"
tar -xf "$PROBE"
"$bb" sha256sum -s -c SHA256SUMS
# Inventory the actual parsed paths via Android's existing mount namespace.
# Only the fixed relative input names below are sent to sha256sum.
[ "$(wc -l < inventory.sha256)" = 217 ]
"$bb" timeout -k 1 8 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -c '
 set -eu
 cd /
 export PATH=/system/bin
 [ "$(getprop ro.hardware)" = unknown ]
 [ "$(getprop ro.boot.init_rc)" = "" ]
 [ "$(getprop ro.product.vendor.device)" = marble ]
 [ "$(getprop ro.zygote)" = zygote64_32 ]
 [ "$(getprop ro.vndk.version)" = 32 ]
 for f in /system/bin/app_process32 /system/bin/app_process64 /vendor/bin/install-recovery.sh /dev/block/by-name /dev/kmsg /vendor/etc/init/hw/init.unknown.rc /init.unknown.rc;do
   [ ! -e "$f" ] && [ ! -L "$f" ] ||exit 25
 done
 [ -x /vendor/bin/poweroffm64 ]
 set -- init.environ.rc system/etc/init/hw/init.rc system/etc/init/hw/init.zygote64_32.rc system/etc/init/*.rc system_ext/etc/init/*.rc vendor/etc/init/*.rc system/bin/on-post-data.sh
 [ "$#" = 217 ]
 sha256sum "$@"
' </dev/null > seen
sort inventory.sha256 > wanted
sort seen |cmp - wanted
echo "inventory=217|exact=1|framework_executables=0|recovery_executable=0|poweroff_executable=1"
"$bb" timeout -k 2 48 taskset -c 0 nice -n 19 unshare --mount --net --ipc --propagation private --fork --kill-child sh ./test.sh "$g"
