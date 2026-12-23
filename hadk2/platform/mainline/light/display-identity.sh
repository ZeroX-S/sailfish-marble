#!/bin/sh
set -eu
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
m=$(pidof mce)
p=/usr/lib64/mce/modules/display.so
rpm -qf "$p"
sha256sum "$p" "/proc/$m/root$p"
ls -l "$p"
f=/sys/kernel/debug/tracing
for n in kprobe_events uprobe_events available_filter_functions;do
 if [ -f "$f/$n" ];then echo "trace=$n|active=$(wc -l <"$f/$n")";fi
done
[ ! -r /proc/config.gz ]||zcat /proc/config.gz |grep -E '^(CONFIG_KPROBES|CONFIG_KPROBE_EVENTS|CONFIG_FUNCTION_TRACER|CONFIG_UPROBE_EVENTS|CONFIG_FTRACE_SYSCALLS)='
for k in /proc/device-tree/soc@0/dsi@ae94000/panel@0/compatible /sys/class/backlight/ae94000.dsi.0/device/of_node/compatible;do if [ -r "$k" ];then tr '\000' '\n' < "$k";fi;done
readlink -f /sys/class/backlight/ae94000.dsi.0
cat /sys/class/backlight/ae94000.dsi.0/bl_power
[ "$(pidof mce)" = "$m" ]
