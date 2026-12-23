#!/bin/sh
# Display and index process identities, installed files only, never query user media.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)|os=5.3.0.26"
date -u +%FT%TZ
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 4 ssu status |grep -E 'Device model|Release|Domain'
for proc in lipstick mce pulseaudio sensorfwd dsme-server localsearch-3 localsearch-extractor-3 tracker-miner-fs-3 thumbnaild jolla-gallery;do
 for pid in $(pidof "$proc" 2>/dev/null ||:);do
    echo "process=$proc|pid=$pid|start=$(awk '{print $22}' "/proc/$pid/stat")|uid=$(stat -c %u "/proc/$pid")"
 done
done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|battery=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "socket=$(stat -c %d:%i /run/display/wayland-0)|failed=$(systemctl --failed --no-legend|wc -l)"
packages='localsearch tinysparql jolla-gallery jolla-gallery-extensions thumbnaild libqt5sparql-tracker-direct nemo-qml-plugin-thumbnailer-qt5 grilo-plugin-tracker adaptation-marble-gallery-iris adaptation-marble-native-aw88263s'
rpm -q --qf 'installed=%{NEVRA}|%{SHA1HEADER}\n' $packages
rpm -V --noscripts $packages
echo 'files_verified=yes'
rpm -ql localsearch tinysparql thumbnaild libqt5sparql-tracker-direct |grep -E '/(bin|libexec|dbus-1|systemd|glib-2.0|etc)/|\\.so\\.[[:digit:]]+$'|head -110
rpm -ql jolla-gallery |grep -E '/bin/|[.]desktop$|[.]qml$|[.]so$' |head -90
for t in gsettings gdbus busctl dbus-send python3 tracker3 tinysparql localsearch localsearch-3 qmlscene qml qml-qt5;do command -v "$t" ||:;done
for f in /usr/share/dbus-1/services/*[Tt]racker* /usr/share/dbus-1/services/*[Ll]ocal[Ss]earch* /usr/share/dbus-1/services/*[Tt]humbnail* /usr/share/applications/jolla-gallery.desktop;do
 [ -f "$f" ] ||continue
 echo "config=$f"
 grep -E '^((X-)?(D-Bus|Sailjail)|Exec|Name|Permissions|SystemdService)' "$f" |head -14 ||:
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
