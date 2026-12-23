#!/bin/sh
# Numeric context lifetimes and attribution to OS components only.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for d in /sys/kernel/debug/kgsl /sys/kernel/debug/kgsl/kgsl-3d0 /sys/kernel/debug/kgsl/kgsl-3d0/contexts /sys/class/kgsl/kgsl-3d0 /sys/kernel/debug/kgsl/contexts;do
 if [ -d "$d" ];then echo "$d";ls -1 "$d" |grep -E '^(ctx|context|proc|pid|[0-9]|active|client|gpu|sched|draw|fd)'|head -29;fi
done
for k in kgsl_context_create kgsl_context_destroy kgsl_issueibcmds;do
 f=/sys/kernel/debug/tracing/events/kgsl/$k/format
 echo "$k"
 grep -E 'field:.*(pid|tgid|context|type)|print fmt:' "$f" |cut -c1-211
done
for f in /sys/kernel/debug/tracing/options/{record-tgid,print-tgid};do [ ! -f "$f" ]||echo "$f=$(cat "$f")";done
for d in /sys/class/kgsl/kgsl/proc /sys/class/kgsl/kgsl-3d0/proc /sys/kernel/debug/kgsl/proc /sys/class/kgsl/proc;do
 if [ -d "$d" ];then echo "class=$d";ls -1 "$d" |wc -l; ls "$d/14607" |head -24; fi
done
for f in /sys/class/kgsl/kgsl-3d0/proc/14607/* /sys/kernel/debug/kgsl/contexts/21;do [ ! -f "$f" ] ||echo "context_key=$f";done
ddir=/sys/kernel/debug/dri/1
for f in "$ddir"/state;do [ ! -r "$f" ]||grep -E 'mode:|active=|plane\[[0-9]+\]:|crtc=crtc' "$f"|head -18;done
echo "end=$(cat /proc/sys/kernel/random/boot_id)|power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
