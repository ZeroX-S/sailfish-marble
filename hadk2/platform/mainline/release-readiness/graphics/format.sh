#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for t in /sys/kernel/tracing /sys/kernel/debug/tracing;do [ ! -r "$t/available_events" ] || break;done
echo "root=$t|clock=$(cat "$t/trace_clock")"
grep -E '^kgsl:.*(ctxt|context)' "$t/available_events"
for e in kgsl_gen7_irq_status adreno_drawctxt_switch kgsl_issueibcmds adreno_cmdbatch_submitted adreno_cmdbatch_retired kgsl_pwr_set_state kgsl_drawctxt_create kgsl_context_create;do
 f=$t/events/kgsl/$e/format
 [ -f "$f" ] ||continue
 echo "event=$e"
 grep -E 'print fmt|field:' "$f" |grep -v 'common_'
done
for f in gpufaults pagefaults preempt_count;do p=/sys/class/kgsl/kgsl-3d0/$f;[ ! -f "$p" ]||echo "$f=$(cat "$p")";done
