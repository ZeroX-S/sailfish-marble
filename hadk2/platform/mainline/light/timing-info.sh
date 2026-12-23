#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
m=$(pidof mce)
echo "mce=$m"
for f in "/proc/$m"/fd/*;do
 p=$(readlink "$f" ||:)
 case "$p" in */backlight/*/brightness) echo "brightness_fd=${f##*/}|path=$p";;esac
done
t=/sys/kernel/debug/tracing
cat "$t/current_tracer" "$t/tracing_on"
grep -E 'backlight|dsi.*(power|transfer|enable)|panel|drm.*commit|sys_(enter|exit)_write$|dpu.*(crtc_enable|start_frame)|mdp.*commit' "$t/available_events" |head -35
for fn in dsi_host_transfer msm_dsi_host_power_on msm_dsi_host_power_off drm_panel_enable xiaomi_m16t_bl_update_status backlight_device_set_brightness;do
 grep -E "^[0-9a-f]+ [a-zA-Z] $fn( |$)" /proc/kallsyms|awk '{print "fn="$3}'|head -2
done
for path in "$t"/events/power/*backlight*/format "$t"/events/*/*backlight*/format;do
 [ ! -e "$path" ] ||grep -E 'field:|print fmt:' "$path"|head -21
done
echo "power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|brightness=$(cat /sys/class/backlight/ae94000.dsi.0/brightness)"
journalctl -b -u mce --no-pager -o short-monotonic|grep 'brightness:.*failures)'|tail -5|cut -c1-210
