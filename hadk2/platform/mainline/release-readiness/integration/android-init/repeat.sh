#!/bin/sh
# Only init properties and existing boot HAL log lines. Never open a HAL.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
pid=$(lxc-info -n android -pH)
[ "$(cat /proc/"$pid"/comm)" = init ]
state(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)|start=$(awk '{print $22}' "/proc/$pid/stat")"
 echo "display=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|mce=$(pidof mce)|dsme=$(pidof dsme-server)|desktop=$(pidof lipstick)|pulse=$(pidof pulseaudio)"
}
before=$(state);echo "$before"
/usr/libexec/marble-official/busybox timeout -k 1 22 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
[ "$(getprop ro.build.version.sdk)" = 32 ]
for n in 1 2 3 4;do
 echo "sample=$n|uptime=$(cut -d' ' -f1 /proc/uptime)|status=$(getprop init.svc.vendor.boot-hal-1-2)|pid=$(getprop init.svc_debug_pid.vendor.boot-hal-1-2)|health=$(getprop init.svc.health-hal-2-1)"
 [ "$n" = 4 ] ||sleep 4
done
logcat -d -t 1300 -v monotonic 'android.hardware.boot@1.2-service:I' '*:S' 2>/dev/null|grep -F 'failed to find device default fstab' |tail -12 ||:
logcat -d -t 1300 -v monotonic 'android.hardware.boot@1.2-service:E' '*:S' 2>/dev/null|grep -F 'Could not read merge status: failed to read default fstab' |tail -12 ||:
EOS
after=$(state);echo "$after"
[ "$before" = "$after" ]
echo "probe=complete|android_control_calls=0"
