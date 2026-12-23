#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
echo boot=$(cat /proc/sys/kernel/random/boot_id)
echo =iris
ls -ld /lib/firmware /lib/firmware/qcom /lib/firmware/qcom/vpu /lib/firmware/qcom/vpu/vpu20_4v.mbn 2>/dev/null || :
find /lib/firmware /vendor/firmware /vendor/firmware_mnt /odm/firmware/ /vendor/etc/firmware /usr/share/marble-halium/ -iname '*vpu20*' 2>/dev/null|head -34
cat /sys/module/firmware_class/parameters/path || :
for p in /sys/class/video4linux/video*/name;do [ ! -e "$p" ] || echo "$p=$(cat "$p")";done
dmesg | grep -Ei 'qcom-iris|vpu20|iris.*(decod|encod|firmware|v4l2)|video-codec|adreno.*(timed|error)|watchdog:|w[sS]a.*(fault|error)|qcom,sm8450-qce'|cut -b1-160|head -44
ls /sys/bus/platform/devices/aa00000.video-codec |head -28
cat /sys/bus/platform/devices/aa00000.video-codec/power/runtime_status
grep -Ei 'VPU|iris|codec|avc' /usr/share/marble-halium/camera/load.order |head -10 || :
echo =csd
ls /usr/share/csd/settings.d/
for f in /usr/share/csd/settings.d/*hw-settings*.ini;do echo "$f";head -40 "$f";done
echo =power
for d in /sys/class/power_supply/*;do echo "supply=${d##*/} type=$(cat "$d/type")";done
head -18 /sys/class/thermal/thermal_zone32/uevent
for dev in /sys/devices/soc*/*/watchdog* /sys/bus/platform/devices/*watchdog*;do [ ! -d "$dev" ] || echo "$dev";done
echo =ssu
rpm -q --whatprovides droid-hal-marble droid-hal-marble-kernel droid-hal-marble-kernel-modules droid-hal-version-marble droid-config-marble ssu-kickstarts-marble kernel-adaptation-halium-marble kernel-adaptation-marble sailfish-release-halium-marble || :
rpm -q --provides droid-config-halium-marble adaptation-marble-halium-official-std |head -24
rpm -q --whatprovides /lib/modules/7.2.8/kernel/drivers/watchdog/qcom-wdt.ko /usr/lib64/qt5/plugins/platforms/libhwcomposer.so /usr/libexec/marble-startup/start-hwc2-session.sh || :
ls -d /sys/class/input/event* |wc -l
for d in /sys/class/input/event*;do printf 'input=%s name=' "${d##*/}";cat "$d/device/name";done
echo =finish
