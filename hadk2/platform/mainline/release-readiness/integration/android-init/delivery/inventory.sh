#!/bin/sh
# Read metadata and hashes. No property writes, service changes or slot operations.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
g=$(lxc-info -n android -pH)
[ "$g" = 1445 ] && [ -r "/proc/$g/stat" ] ||exit 10
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lxc=$g|kernel=$(uname -r)|os=5.3.0.26|arch=$(uname -m)"
date -u +%FT%TZ
"$bb" timeout -k 1 4 ssu status | grep -iE 'release|flavour|domain|model' ||:
rpm -q --qf 'unit=%{NEVRA}|%{SHA1HEADER}\n' droid-config-halium-marble adaptation-marble-halium-official-std adaptation-marble-native-aw88263s lxc rpm
if rpm -q adaptation-marble-init-policy;then exit 11;fi
for f in /usr/libexec/marble-official/start-android /usr/libexec/marble-startup/prepare-graphics.sh /usr/share/marble-halium/android.conf /run/marble-halium/android.conf /etc/marble-halium/codec2-software/android.conf /etc/systemd/system/droid-hal-init.service.d/zz-marble-graphics-start.conf;do
 sha256sum "$f"
 rpm -qf "$f" ||:
done
systemctl show droid-hal-init -p MainPID -p NRestarts -p ActiveState -p ExecStart -p ExecStartPre -p FragmentPath -p DropInPaths
for p in lipstick pulseaudio mce sensorfwd usb_moded hwservicemanager dsme-server;do
 pid=$(pidof "$p")
 echo "process=$p|pid=$pid|start=$(awk '{print $22}' "/proc/$pid/stat")"
done
root=/run/marble-halium/root
cd "$root"
for f in init.environ.rc system system_ext vendor vendor/etc/init/vendor.sensors.sscrpcd.rc system/bin/on-post-data.sh system/etc/init/hw/init.rc system_ext/etc/init;do
 stat -c 'host=%n|%F|%u:%g:%a|%d:%i' "$f"
 if [ -L "$f" ];then readlink "$f";fi
done
sha256sum vendor/etc/init/vendor.sensors.sscrpcd.rc /run/marble-halium-sensors/sscrpcd.rc
for pattern in 'system/etc/init/hw/*.rc' 'system/etc/init/*.rc' 'vendor/etc/init/*.rc' 'system/system_ext/etc/init/*.rc' 'system_ext/etc/init/*.rc' 'product/etc/init/*.rc' 'odm/etc/init/*.rc';do
 set -- $pattern
 echo "files=$pattern|$#"
 if [ "$#" -le 12 ];then for file in "$@";do [ ! -f "$file" ] ||sha256sum "$file";done;fi
done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temperature=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)|charge=$(cat /sys/class/power_supply/qcom-battmgr-bat/capacity)"
echo "available_kib=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)"
for f in /run/marble-halium/hardware-policy /run/mbl-estage.* /usr/share/marble-init-policy /run/marble-light-package.*;do [ ! -e "$f" ] && [ ! -L "$f" ] ||exit 12;done
for c in make cc1 ld rpmbuild;do if pidof "$c" >/dev/null;then exit 13;fi;done
echo "end=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
