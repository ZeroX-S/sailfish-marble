#!/bin/sh
# Public package metadata and process identities only.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
[ "$(uname -r):$(id -u)" = 7.2.8:0 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
n=adaptation-marble-dsme-temperature
rpm -q --qf 'observer=%{NEVRA}|%{SHA1HEADER}\n[%{FILENAMES}|%{FILEMODES:octal}|%{FILEDIGESTS}\n]' "$n"
rpm -q --scripts "$n"
rpm -V --noscripts "$n" dsme adaptation-marble-native-aw88263s
for f in /etc/dsme/modules.conf /usr/lib64/dsme/marble-thermal.so;do
 stat -c 'path=%n|%u:%g:%a|links=%h|ino=%i' "$f"
 [ ! -L "$f" ] && [ -f "$f" ] && [ "$(rpm -qf --qf '%{NAME}' "$f")" = "$n" ]
done
for p in TRIGGERNAME TRANSFILETRIGGERNAME FILETRIGGERNAME;do
 echo "class=$p"
 entries=$(rpm -qa --qf "[%{=NAME}|%{$p}\n]" 2>&1)
 if printf '%s\n' "$entries"|grep -E 'error:|incorrect format';then exit 13;fi
 printf '%s\n' "$entries"|awk -F'|' 'NF==2 && $2!=""{k++; if($2=="/" || $2=="/usr" || $2=="/etc" || $2=="/usr/lib64" || $2~/marble|dsme/)print "trigger=" $0} END{print "records="k+0}'
done
for app in mce dsme dsme-server hwservicemanager sensorfwd usb_moded lipstick pulseaudio;do
 p=$(pidof "$app")
 echo "app=$app|pid=$p|start=$(awk '{print $22}' /proc/$p/stat)"
done
psid=$(pidof dsme-server)
awk '$6~/marble-thermal[.]so|marble-iphb[.]so/{n++} END{print "loaded="n+0}' "/proc/$psid/maps"
echo "android=$(lxc-info -n android -pH)"
systemctl show marble-halium-camera -p MainPID -p NRestarts -p ActiveState
df -Pk / /run
echo "failed=$(systemctl --failed --no-legend|wc -l)|bl=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' |sort |sha256sum
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
