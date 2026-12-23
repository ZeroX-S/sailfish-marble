#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible | grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)"
date -u +%FT%TZ
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 4 ssu status|grep -E 'Device model|Release|Domain'
rpm -q --qf 'owner=%{NEVRA}|%{SHA1HEADER}\n' lxc adaptation-marble-startup-readiness adaptation-marble-halium-official-std adaptation-marble-dsme-temperature adaptation-marble-native-aw88263s
rpm -V --noscripts lxc adaptation-marble-startup-readiness adaptation-marble-native-aw88263s adaptation-marble-dsme-temperature
[ "$(lxc-info -n android -pH)" = 1445 ]
for p in /usr/bin/lxc-start /usr/bin/lxc-info /usr/lib64/liblxc.so.1 /usr/bin/lxc-wait /usr/libexec/marble-official/busybox /usr/libexec/marble-official/start-android /usr/share/marble-halium/android.conf /run/marble-halium/android.conf /run/marble-halium-sensors/sscrpcd.rc /usr/libexec/marble-startup/prepare-graphics.sh;do
 if [ -f "$p" ];then sha256sum "$p";else echo "missing=$p";fi
done
echo "launcher=$(command -v lxc-start)|version=$(lxc-start --version)"
for f in /proc/self/cgroup /proc/1445/cgroup;do
 echo "group=$f"
 cat "$f"
done
for n in user net pid mnt cgroup ipc uts;do stat -Lc "namespace=$n|%i" "/proc/1445/ns/$n";done
for f in /usr/lib/systemd/system/droid-hal-init.service /usr/lib/systemd/system/droid-hal-init.service.d/*.conf /etc/systemd/system/droid-hal-init.service.d/*.conf;do
 [ -f "$f" ] ||continue
 echo "unit_file=$f"
 grep -E '^(Exec|Before=|After=|Condition|Timeout|KillMode=|Type=|Requires=|Wants=|Restart=|Protect|Private|Bind|Runtime)' "$f"|cut -c1-170 ||:
done
for name in /run/marble-halium /run/marble-halium/root /run/marble-halium/root/system /run/marble-halium/root/vendor /run/marble-halium/hardware-policy /run/marble-halium-sensors /usr/share/marble-init-policy /usr/share/lxc/config/common.conf;do
 if [ -L "$name" ];then echo "link=$name"
 elif [ -e "$name" ];then stat -c 'item=%n|%a:%u:%g' "$name";else echo "absent=$name";fi
done
for p in hwservicemanager lipstick mce dsme-server pulseaudio sensorfwd usb_moded;do
 id=$(pidof "$p")
 echo "process=$p|pid=$id|start=$(awk '{print $22}' /proc/"$id"/stat)"
done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "failed=$(systemctl --failed --no-legend|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
