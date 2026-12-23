#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# One current-boot snapshot. Do not trigger hardware or load graphics services.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
state=/var/lib/marble-boot-history
result=/run/marble-boot-feedback-result
current=/proc/sys/kernel/random/boot_id
bb=/usr/libexec/marble-official/busybox
[ "$(id -u)" = 0 ] && [ -f /run/marble-hardware ] &&
    [ "$(uname -r)" = 7.2.8-marble-hadk2 ] || exit 1
[ ! -L "$state" ] && [ -d "$state" ] && [ "$(stat -c '%u:%g:%a' "$state")" = 0:0:700 ] || exit 1
boot=$(cat "$current")
printf '%s\n' "$boot" |grep -Eq '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$'
cd "$state"
work=$(mktemp -d .snapshot.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
trap 'exit 1' HUP INT TERM
# Files are keyed by boot ID and sorted by a sequence, independent of the RTC.
seq=0
entry=
for f in ????????-????????-????-????-????-????????????.state; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    printf '%s\n' "$f" | grep -Eq '^[0-9]{8}-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.state$' || continue
    seq=$(printf '%s\n' "${f%%-*}" |awk '{print $1+0}')
    if [ "${f#*-}" = "$boot.state" ];then entry=$f;fi
    echo "$f" >> "$work/list"
done
if [ -z "$entry" ]; then
    [ "$seq" -lt 99999999 ]
    entry=$(printf '%08d-%s.state' "$((seq + 1))" "$boot")
    echo "$entry" >> "$work/list"
fi
# Only copy known fields from R3. Unknown or stale data never counts as success.
report=missing
if [ -f "$result" ] && [ ! -L "$result" ] && [ "$(stat -c %s "$result")" -le 2048 ];then
    report=invalid
    if awk -F= -v b="$boot" '
      BEGIN { split("initial_verified mce_initial_ready visible_samples lit_samples stage_mask own_framebuffer handoff_framebuffer master_held resources_released started_ms ready_ms finished_ms mce_attempts",a," "); for(i in a) numeric[a[i]]=1 }
      NF!=2 || seen[$1]++ {bad=1; next}
      $1=="format" {if($2!="marble-boot-feedback-v3")bad=1;next}
      $1=="boot_id" {if($2!=b)bad=1;next}
      $1=="status" && $2~/^(running|handoff-complete|startup-error|stopped|unavailable|skipped)$/ {status=$2; print; next}
      $1=="reason" && $2~/^[A-Za-z0-9_.-]*$/ && length($2)<=100 {print; next}
      ($1 in numeric) && $2~/^[0-9]+$/ && length($2)<=15 {n[$1]=$2;print;next}
      {bad=1}
      END {
        if(bad||!seen["boot_id"]||!seen["format"]||status==""||!seen["reason"])exit 1
        for(k in numeric)if(!seen[k])exit 1
        if(n["lit_samples"]+0>n["visible_samples"]+0)exit 1
        if(status=="handoff-complete" && (n["finished_ms"]+0<n["ready_ms"]+0 || !n["resources_released"] || n["master_held"]+0!=0))exit 1
      }' "$result" > "$work/filtered"; then report=valid; fi
fi
# A later missing file may be a cleanup race. Keep a valid earlier result.
if [ -L "$entry" ] || [ -d "$entry" ];then exit 1;fi
if [ "$report" != valid ] && [ -f "$entry" ] && grep -qx 'report=valid' "$entry";then
    echo "marble_boot_history=kept|new_report=$report"
    exit 0
fi
{
    printf 'format=marble-boot-history-v1\nboot_id=%s\nreport=%s\n' "$boot" "$report"
    if [ "$report" = valid ];then cat "$work/filtered";fi
    for u in marble-boot-feedback marble-halium-hwc2-prepare marble-halium-sensor-prepare droid-hal-init marble-halium-hwc2-session start-user-session display;do
        if "$bb" timeout -k 1 2 systemctl show "$u.service" -p ActiveState -p Result -p ExecMainStatus > "$work/unit" 2>/dev/null;then
            awk -F= -v name="$u" 'NF==2 && $1~/^(ActiveState|Result|ExecMainStatus)$/ && $2~/^[a-z0-9_-]+$/ {print name"."$0}' "$work/unit"
        else echo "$u.query=unavailable";fi
    done
    # dmesg may precede journald. Persist timestamps and counts, never raw logs.
    dmesg 2>/dev/null | awk '
          /^\[[[:space:]]*[0-9]+\.[0-9]+\]/ {
            t=$0;sub(/^\[[[:space:]]*/,"",t);sub(/\].*/,"",t)
            if(/boot_kpi: M - DRIVER GPU Ready$/ && !ready)ready=t
            if(/marble_hwc2_prepare=blocked/ && !failure)failure=t
            if(/marble_hwc2_prepare=ready/ && !ok)ok=t
            if(/kgsl.*Runtime PM usage count underflow/)pm++
            if(/kgsl.*AHB bus error/)ahb++
          }
          END {if (!NR) { print "kernel_window=unavailable";exit } printf "gpu_ready_s=%s\ngraphics_failure_s=%s\ngraphics_ready_s=%s\nkgsl_pm_underflow=%d\nkgsl_ahb=%d\n",ready, failure, ok, pm+0, ahb+0}'
} > "$work/new"
[ "$(cat "$current")" = "$boot" ]
mv -f "$work/new" "$entry"
awk 'NR>8 {print names[NR-8]} {names[NR]=$0}' "$work/list" |while read -r old;do
    [ "$old" = "$entry" ] || rm -f -- "$old"
done
echo "marble_boot_history=stored|boot=$boot|report=$report"
