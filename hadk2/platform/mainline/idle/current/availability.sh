#!/bin/sh
# Only report kernel support for non-invasive timing, no probe registration here.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
t=/sys/kernel/debug/tracing
echo "tracers=$(cat "$t/available_tracers")"
for x in options/funcgraph-retval options/funcgraph-depth set_graph_function set_ftrace_filter set_graph_notrace max_graph_depth;do
 [ ! -f "$t/$x" ] ||echo "feature=$x"
done
grep -E '^(ath11k_dp_service_mon_ring|ath11k_dp_rx_process_mon_rings|ath11k_dp_rx_process_mon_status|ath11k_dp_rx_reap_mon_status_ring)( |$)' "$t/available_filter_functions" ||:
for x in /sys/module/ath11k/parameters/* /sys/module/ath11k_pci/parameters/*;do
 [ ! -f "$x" ] ||echo "parameter=${x##*/}"
done
for x in /sys/class/net/wlan0/carrier /sys/class/net/wlan0/operstate /sys/class/net/wlan0/device/power/runtime_status /sys/class/net/wlan0/device/power/control;do [ ! -f "$x" ] ||echo "$x=$(cat "$x")";done
[ ! -r /proc/config.gz ] ||/usr/libexec/marble-official/busybox zcat /proc/config.gz|grep -E '^(CONFIG_(HZ=|ATH11K|NO_HZ|FUNCTION_GRAPH_TRACER))'
echo "end=$(cat /proc/sys/kernel/random/boot_id)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
