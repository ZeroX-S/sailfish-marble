#!/bin/sh
set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
journalctl -b -k --no-pager -o short-monotonic|awk '/qcom-iris/ {if ($0~/session info received/ && $0~/0x6000001/) {print; n++;next};print substr($0,1,200)}END{print "hfi_unsupported="n}'
for f in /sys/bus/platform/devices/aa00000.video-codec/power/runtime_status /sys/module/qcom_iris/refcnt /sys/class/backlight/ae94000.dsi.0/bl_power;do echo "$f=$(cat "$f")";done
