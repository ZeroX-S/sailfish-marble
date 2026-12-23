#!/bin/sh
# Only compositor and kernel markers, no screenshots or input requests.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|uptime=$(cut -d' ' -f1 /proc/uptime)"
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 5 journalctl -b -u marble-boot-feedback.service --no-pager -o cat |grep -E '^marble_boot_(scanout|feedback|lamp)=' |cut -c1-200 |head -15
pid=$(pidof lipstick)
echo "lipstick=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)|wayland=$(stat -c %F /run/display/wayland-0)"
"$bb" timeout -k 1 6 journalctl --no-pager -b "_PID=$pid" -o cat |awk '
 tolower($0)~/lockscreen|lock.screen/{a++}
 tolower($0)~/qml.*(error|unavailable|not found)/{b++}
 tolower($0)~/(egl|hwc|gralloc).*(error|fail)/{c++}
 END{print "desktop_records="NR"|lockscreen_refs="a+0"|qml_errors="b+0"|graphics_errors="c+0}'
for method in get_display_status get_tklock_mode;do
 v=$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$method")
 echo "$method=$v"
done
"$bb" timeout -k 1 5 journalctl -b -k --no-pager -o cat |awk 'tolower($0)~/kgsl/ && tolower($0)~/ahb/{a++} END{print "ahb="a+0}'
for f in /sys/class/drm/card*-DSI-*/status /sys/class/drm/card*-DSI-*/modes;do [ ! -f "$f" ] ||echo "output=$f|$(head -1 "$f")";done
awk '/^MemTotal:/{print "ram_kb="$2}' /proc/meminfo
echo "failed=$(systemctl --no-legend --failed|wc -l)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|end=$(cat /proc/sys/kernel/random/boot_id)"
