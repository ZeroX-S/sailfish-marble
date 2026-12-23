#!/bin/sh
set -eu
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for k in max_display_brightness_levels display_brightness_level_step display_brightness;do
 echo "$k=$(busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_config o "/system/osso/dsm/display/$k")"
done
printf 'candidate_sha=';sha256sum /usr/libexec/marble-als/mce
journalctl -b -u mce.service -n 350 -o cat --no-pager |grep -Ei 'brightness path|initial display|backlight|maximum brightness|suspend disabled|sysfs|mce.*starting'|tail -16|cut -c1-152
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
