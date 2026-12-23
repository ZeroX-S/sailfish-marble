#!/bin/sh
# Read identity, resources and counters only. Never read user profiles.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(uname -r)" = 7.2.8 ]
echo "device=marble|system=5.3.0.26|kernel=7.2.8|arch=$(uname -m)"
ssu status |grep -E 'Device release|Device model|Device brand'
rpm -q --qf 'installed=%{NEVRA}|%{SHA1HEADER}\n' connman connman-configs-sailfish connman-plugin-vpn-wireguard adaptation-marble-native-aw88263s
echo "connman=$(pidof connmand)|lipstick=$(pidof lipstick)|pulse=$(pidof pulseaudio)|container=$(lxc-info -n android -pH)"
sha256sum /usr/sbin/connmand /proc/5874/exe
echo "power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)|charge=$(cat /sys/class/power_supply/qcom-battmgr-bat/capacity)"
awk '/^MemAvailable:/{print "available_kib="$2}' /proc/meminfo
stat -f -c 'space=%n|blocks=%b|available=%a|block=%S|free_inodes=%d' / /run
for k in /marble-trial10 /marble-trial9 /run/mbl-net.* /run/marble-alscc.* /run/marble-wave11e-probe.*;do
 [ ! -e "$k" ] && [ ! -L "$k" ] ||exit 57
done
echo "trial10=absent|netlab=absent|build=absent|end=$(cat /proc/sys/kernel/random/boot_id)"
