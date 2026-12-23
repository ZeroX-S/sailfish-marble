#!/bin/sh
set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
echo pid=$(pidof lipstick)
echo power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)
echo '58d708d64ba38c990c8ca9b9e27fde917be9fe5be66a434563e2a47b6109e1bb  /usr/lib64/libhybris-platformcommon.so.1.0.0'|sha256sum -c -
pkg=$(rpm -qa --qf '%{NAME}\n'|grep '^libhybris'|sort)
rpm -V --noscripts $pkg qt5-qpa-hwcomposer-plugin
echo rpm_count=$(echo "$pkg"|wc -l)
echo remaining_temp=$(find /run -type d -maxdepth 1 -name 'marble-hybris-*'|wc -l)
ldd -r /usr/lib64/libhybris-platformcommon.so.1.0.0 2>&1|grep 'undefined symbol:' |awk '{print $3}' |sort
systemctl show sensorfwd mce dsme marble-halium-camera -p MainPID -p NRestarts -p Id -p Result
total=$(systemctl show sensorfwd mce dsme marble-halium-camera -p NRestarts --value|awk 'NF==1 && $1~/^[0-9]+$/{n++;a+=$1}END{if(n!=4)exit 1;print a+0}')
echo unexpected_restarts=$total
echo failures=$(systemctl --failed --no-legend --no-pager |wc -l)
