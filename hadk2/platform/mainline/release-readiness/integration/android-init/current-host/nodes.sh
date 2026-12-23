#!/bin/sh
# Compare device numbers only. Do not open a hardware fd.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
p=$(lxc-info -n android -pH)
echo "boot=$boot|kernel=$(uname -r)|pid=$p"
number(){
 [ -c "$1" ] ||return 11
 id=$(stat -Lc %t:%T "$1")
 printf '%d:%d' "0x${id%:*}" "0x${id#*:}"
}
stage=/run/marble-hwc2-prepare
for n in /sys/class/kgsl/kgsl-3d0/dev /sys/class/dma_heap/system/dev /sys/class/drm/card1/dev /sys/class/misc/sdsprpc-smd/dev;do
 if [ -f "$n" ];then echo "sys=$n|$(cat "$n")";fi
done
for n in /dev/kgsl-3d0 /dev/dri/card1 /dev/dma_heap/system "$stage"/dev/card0 "$stage"/dev/card1 "$stage"/dev/qcom,system "$stage"/dev/kgsl-3d0 /run/marble-halium-sensors/dev/sdsp;do
 if [ -c "$n" ];then echo "node=$n|$(number "$n")";fi
done
for n in kgsl-3d0 dri/card0 dri/card1 dma_heap/qcom,system sdsprpc-smd binder hwbinder vndbinder;do
 dev=$(number "/proc/$p/root/dev/$n")
 echo "guest=$n|$dev"
done
echo "owner=$(readlink -f /sys/class/kgsl/kgsl-3d0/device)"
echo "binding=$(findmnt -rn -o FSTYPE --mountpoint /usr/share/marble-halium/android.conf)|hwc=$(stat -Lc %d:%i "$stage/android.conf")|profile=$(stat -Lc %d:%i /usr/share/marble-halium/android.conf)"
sha256sum /usr/share/marble-halium/android.conf /run/marble-halium/android.conf
[ "$(cat "$stage/boot-id")" = "$boot" ]
echo "end=$(cat /proc/sys/kernel/random/boot_id)|pid=$(lxc-info -n android -pH)"
