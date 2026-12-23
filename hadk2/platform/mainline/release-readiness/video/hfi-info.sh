#!/bin/sh
set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
for p in /sys/kernel/tracing /sys/kernel/debug/tracing;do
 [ -e "$p/available_events" ]||continue
 echo "root=$p"
 grep -i 'iris\|v4l2:' "$p/available_events"|head -22||:
 grep -E '^iris_.*(create_packet|create_header|_write|_packet|session_set_property)' "$p/available_filter_functions" 2>/dev/null|cut -d' ' -f1|head -15||:
done
grep -E ' iris_|\\biris_' /proc/kallsyms|awk '/gen2_.*packet|iris_hfi_queue_cmd_write/ {print $2,$3}'|sort -u|head -20
grep ' iris$' /proc/interrupts
cat /sys/module/qcom_iris/refcnt /sys/module/qcom_iris/srcversion 2>/dev/null||:
