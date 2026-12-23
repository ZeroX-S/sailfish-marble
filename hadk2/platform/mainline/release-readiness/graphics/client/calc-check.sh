#!/bin/sh
# Verify complete teardown of the disposable PID namespace only.
set -eu
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for path in /run/marble-gpu.* /run/marble-alscc.* /usr/libexec/marble-turnip /sys/kernel/tracing/instances/marble-gpu.* /sys/kernel/debug/tracing/instances/marble-gpu.*;do
 [ ! -e "$path" ] && [ ! -L "$path" ] ||exit 11
done
if pidof calc-server >/dev/null;then exit 12;fi
if grep -E '/run/marble-gpu[.]' /proc/self/mountinfo;then exit 13;fi
echo 'private_paths=0|private_server=absent|private_mounts=0'
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|battery=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "status=$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)|faults=$(cat /sys/class/kgsl/kgsl-3d0/gpufaults)"
echo "lipstick=$(pidof lipstick)|start=$(awk '{print $22}' /proc/14607/stat)|socket=$(stat -c %d:%i /run/display/wayland-0)"
echo "failed=$(systemctl --failed --no-legend|wc -l)"
/usr/libexec/marble-official/busybox timeout -k 1 6 taskset -c 0 nice -n 19 journalctl --no-pager -b -k -o short-monotonic |awk '
 tolower($0)~/kgsl/ && tolower($0)~/ahb/{n++} /calc-server/ && /segfault|abort|trap |core dump/{c++} END{print "retained_ahb="n+0"|kernel_dumps="c+0}'
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
