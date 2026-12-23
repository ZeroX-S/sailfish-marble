#!/bin/sh
# Restrict output to RX status handling, nothing from packet contents.
set -eu
t=/sys/kernel/debug/tracing
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
grep -E '^ath11k_(dp_service_mon_ring|dp_rx_(process_mon_status|process_mon_rings|alloc_mon_status_buf|reap_mon_status_ring|mon_buf_done|mon_status_bufs_replenish)|hal_rx_buf_addr_info_(get|set)|hal_srng_src_(peek|get_next_entry)|hal_srng_access_(begin|end))([ .]|$)' "$t/available_filter_functions"
[ "$(cat "$t/current_tracer"):$(cat "$t/tracing_on")" = nop:0 ]
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
