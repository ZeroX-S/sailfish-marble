#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)|os=5.3.0.26"
ssu status 2>/dev/null |grep -E '^(Device release|Device model|Device UID|Release):' |grep -v UID ||:
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|wifi=$(cat /sys/class/net/wlan0/carrier)|failed=$(systemctl --no-legend --failed|wc -l)"
for x in lipstick pulseaudio maliit-server mce connmand; do
 pid=$(pidof "$x" ||true)
 if [ -n "$pid" ];then echo "proc=$x|pid=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)";else echo "not_active=$x";fi
done
if command -v busctl >/dev/null;then
 busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_display_status ||:
fi
rpm -qa |grep -E '^(adaptation-marble-.*(pinyin|aw88263s)|.*[Kk]eyboard|maliit|.*[Tt][Tt]9|qt5-qt(core|declarative|gui)-[0-9]|fingerterm-[0-9]|.*[Pp]inyin)'|sort
rpm -V --noscripts adaptation-marble-pinyin-compat jolla-keyboard jolla-keyboard-keypad jolla-keyboard-layout-chinese
rpm -ql jolla-keyboard-layout-chinese
cd /usr/share/maliit/plugins/com/jolla
ls -1 handlers
ls -1 layouts |grep -Ei 'en[_.]|[Cc]hin|zh|[0-9]|symbol|[Tt]t|stroke|number'
ls -1
cat layouts/layouts_chinese.conf
echo "payload=$(rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum|cut -c1-64)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
