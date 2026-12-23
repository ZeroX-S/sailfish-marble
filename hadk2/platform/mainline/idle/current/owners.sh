#!/bin/sh
# Report only per-thread counters of system processes within the Android LXC.
# Names are classified on device. No arguments, threads of apps or kernel addresses.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
b=$(cat /proc/sys/kernel/random/boot_id)
[ "$b" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
cg=/sys/fs/cgroup/lxc.payload.android
[ -r "$cg/cpu.stat" ] && [ "$(cat /proc/1445/cgroup)" = 0::/lxc.payload.android ]
idle(){
 [ "$(lxc-info -n android -pH)" = 1445 ] && [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] &&
 [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ] &&
 [ "$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)" = suspended ] &&
 [ "$(pidof lipstick):$(pidof pulseaudio):$(pidof sensorfwd)" = 14607:14539:28900 ]
}
snapshot(){
 idle || exit 30
 echo "sample=$1|time=$(cut -d' ' -f1 /proc/uptime)|boot=$b|display=4"
 awk '$1=="usage_usec"{print "us="FILENAME"|"$2}' /sys/fs/cgroup/cpu.stat /sys/fs/cgroup/*.slice/cpu.stat "$cg/cpu.stat"|grep -E '^us=/sys/fs/cgroup/(system.slice/|user.slice/|lxc.payload.android/|machine.slice/|)cpu.stat[|]'
 for n in $(cat "$cg/cgroup.procs");do
   [ -r "/proc/$n/stat" ] ||continue
   [ "$(readlink /proc/$n/ns/pid 2>/dev/null||:)" = "$(readlink /proc/1445/ns/pid)" ] ||continue
   x=$(readlink "/proc/$n/exe" 2>/dev/null ||:)
   case "$x" in
      */bin/init|*/bin/logd|*/bin/servicemanager|*/bin/hwservicemanager|*/bin/vndservicemanager|*/bin/bootctl|*/bin/sh|*/bin/toybox|*/bin/ipacm|*/bin/ueventd|*/bin/hw/android.hardware.boot@*|*/bin/surfaceflinger|*/bin/hw/vendor.qti.hardware.*) kind=${x##*/};;
      *) kind=other;;
   esac
   taskset -c 0 nice -n 19 awk -v tag="$kind" -v n="$n" '$1==n && NF>=22{print "process="n"|label="tag"|start="$22"|self="$14+$15"|child="$16+$17}' /proc/"$n"/stat 2>/dev/null||:
   taskset -c 0 nice -n 19 awk -v pid="$n" '{split(FILENAME,a,"/");if(NF==3)printf "thread=%s.%s|ns=%s|times=%s\n",pid,a[5],$1,$3}' /proc/"$n"/task/*/schedstat 2>/dev/null ||:
 done
 echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
}
snapshot first
sleep 16
snapshot last
idle || exit 31
echo "end=$b"
