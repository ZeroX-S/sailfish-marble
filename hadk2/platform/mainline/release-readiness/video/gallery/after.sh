#!/bin/sh
# End-state inventory, no access to the contents of a real user's index or cache.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)|os=5.3.0.26"
date -u +%FT%TZ
for path in /run/marble-photo.* /run/marble-alscc.* /usr/lib64/marble-gallery /usr/share/licenses/adaptation-marble-gallery-preview;do
 [ ! -e "$path" ] && [ ! -L "$path" ] ||exit 47
done
if rpm -q adaptation-marble-gallery-preview >/dev/null;then exit 49;fi
echo 'private=clean|installed=0'
packages='localsearch tinysparql jolla-gallery jolla-gallery-extensions thumbnaild libqt5sparql-tracker-direct nemo-qml-plugin-thumbnailer-qt5 grilo-plugin-tracker adaptation-marble-gallery-iris adaptation-marble-native-aw88263s'
rpm -q --qf 'installed=%{NEVRA}|%{SHA1HEADER}\n' $packages
rpm -V --noscripts $packages qt5-qtdocgallery qt5-qtdeclarative qt5-qtgui qt5-qtdeclarative-qtquick libqt5sparql mlite-qt5 qt5-qtcore qt5-qtdbus sailfish-components-gallery-qt5
echo 'files_verified=yes'
sha256sum /usr/lib64/libnemothumbnailer-qt5.so.1.0.12 /usr/bin/thumbnaild
for proc in lipstick mce pulseaudio sensorfwd dsme-server localsearch-3 localsearch-extractor-3 tracker-miner-fs-3 thumbnaild jolla-gallery qmlscene;do
 for pid in $(pidof "$proc" 2>/dev/null ||:);do
    echo "process=$proc|pid=$pid|start=$(awk '{print $22}' "/proc/$pid/stat")|uid=$(stat -c %u "/proc/$pid")"
 done
done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|battery=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "socket=$(stat -c %d:%i /run/display/wayland-0)|failed=$(systemctl --failed --no-legend|wc -l)"
cd /usr/share/marble-native-aw88263s
sha256sum -c SHA256SUMS
[ "$(od -An -tx1 -v /sys/module/snd_soc_aw88261/notes/.note.gnu.build-id | tr -d ' \n')" = 040000001400000003000000474e5500471b065a141cfc2b914b26a4dcff08379b768635 ]
[ "$(cat /sys/module/snd_soc_aw88261/parameters/marble_top_legacy)" = Y ]
[ "$(cat /sys/module/snd_q6apm/parameters/marble_tdm_endpoint)" = 2 ]
[ "$(cat /sys/module/q6prm_clocks/parameters/marble_v9_tdm)" = Y ]
systemctl is-active --quiet marble-halium-audio-prepare.service
echo "candidate11=preserved|end=$(cat /proc/sys/kernel/random/boot_id)"
