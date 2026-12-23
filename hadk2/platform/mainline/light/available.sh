#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
t=/sys/kernel/debug/tracing
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
cat "$t/available_tracers"
grep -E '^(backlight_device_set_brightness|msm_dsi_host_power_on|msm_dsi_host_power_off|dsi_host_transfer|xiaomi_m16t_bl_update_status|drm_panel_enable|drm_panel_disable|drm_panel_prepare|drm_panel_unprepare|dpu_crtc_atomic_enable|dpu_crtc_atomic_disable|brightness_store)([ .]|$)' "$t/available_filter_functions"|head -28
ls "$t/options"|grep -E 'ret|graph' |head -18
echo "available=$(wc -l < "$t/uprobe_events")"
echo "display=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
