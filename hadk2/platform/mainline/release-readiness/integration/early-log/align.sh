#!/bin/sh
# Retain timestamps, fixed display states, and the numeric AHB register pair.
# Use journald's monotonic receipt clock for BOTH streams. Printk times stay
# separate; they can differ by more than one video frame.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for stream in k m;do
    case "$stream" in k)set -- -k;;m)set -- -u mce.service;;esac
    /usr/libexec/marble-official/busybox timeout -k 1 10 taskset -c 0 nice -n 19 journalctl --no-pager -b "$@" -o export |awk -v stream="$stream" '
    function emit(){
        if (kind=="")return
        if (!mono || (stream=="k" && !source))invalid++
        else {print "row="stream"|"mono"|"source"|"kind;good++}
    }
    /^__CURSOR=/ {emit();mono=source=kind="";entries++;next}
    /^__MONOTONIC_TIMESTAMP=[0-9]+$/ {split($0,x,"=");mono=x[2];next}
    /^_SOURCE_MONOTONIC_TIMESTAMP=[0-9]+$/ {split($0,x,"=");source=x[2];next}
    /^MESSAGE=/ && stream=="m" && /current display state = (ON|OFF|DIM|POWER_UP|POWER_DOWN|LPM_OFF|LPM_ON|UNDEF)$/ {
        kind=$NF;next
    }
    /^MESSAGE=/ && stream=="k" && tolower($0)~/kgsl/ && tolower($0)~/ahb/ {
      if ($0~/CP_RL_ERROR_DETAILS_0:0x10008e07 CP_RL_ERROR_DETAILS_1:0x12144$/)kind="AHB"
      else kind="other"
    }
    END{emit();print "total="stream"|"entries+0"|"good+0"|"invalid+0}'
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
