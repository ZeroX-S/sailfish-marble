#!/bin/sh
# Timestamps and counters only. Never export journal text, boot arguments,
# filenames with machine IDs, serial numbers, or previous session contents.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|os=5.3.0.26|kernel=$(uname -r)"
bb=/usr/libexec/marble-official/busybox
for f in systemd-journal-flush.service local-fs.target systemd-journald.service;do
 echo "unit=$f"
 systemctl show "$f" -p ActiveEnterTimestampMonotonic -p ExecMainStartTimestampMonotonic -p ExecMainExitTimestampMonotonic -p Result -p NRestarts -p ActiveState
done
for f in /etc/systemd/journald.conf /usr/lib/systemd/system/systemd-journal-flush.service /usr/lib/systemd/system/systemd-journald.service;do
 if [ -f "$f" ];then sha256sum "$f";rpm -qf "$f";fi
done
for f in /var/log/journal/*/*.journal /var/log/journal/*/*.journal~;do
 if [ -f "$f" ];then stat -c 'file_size=%s|blocks=%b' "$f";fi
done
for cmd in dd dmesg;do command -v "$cmd";done
dd --help 2>&1 |grep -i -e 'nonblock' -e 'iflag' |head -4 ||:
"$bb" timeout -k 1 24 taskset -c 0 nice -n 19 sh -eu <<'INNER'
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 3 journalctl --no-pager --disk-usage
journalctl -b -u systemd-journald.service --no-pager -o short-monotonic | awk '
/^\[[ ]*[0-9]+[.][0-9]+\]/ {
 split($0,a,"]");sub(/^\[[ ]*/,"",a[1])
 if(!n++)first=a[1];last=a[1]
 if($0~/Time spent on flushing/)flush=a[1]
 if($0~/Missed .* kernel messages/)miss++
 if($0~/Rotating|rotat[ei]|journal.*full/)rotate++
}
END { print "journald_first="first"|last="last"|flushed_at="flush"|missed_reports="miss+0"|rotations="rotate+0 }'
journalctl -b -k --no-pager -o export |awk '
 /^__MONOTONIC_TIMESTAMP=[0-9]+$/ {split($0,x,"=");t=x[2]+0}
 /^_SOURCE_MONOTONIC_TIMESTAMP=[0-9]+$/ {split($0,x,"=");u=x[2]+0; if(u<15000000){bins[int(u/1000000)]++; delay=t-u;if(delay>hi)hi=delay;if(delay<lo)lo=delay} }
 END { for (i=0;i<15;i++)print "second="i"|n="bins[i]+0;print "receive_minus_source_us="lo+0","hi+0 }'
for idx in 0 -1 -2 -3;do
 journalctl -b "$idx" -k -o export --no-pager 2>/dev/null |awk -F= -v idx="$idx" '
 /^_SOURCE_MONOTONIC_TIMESTAMP=[0-9]+$/{ if(!n++)first=$2;last=$2 }
 /^MESSAGE=Linux version /{version++}
 /^MESSAGE=Machine model: Marble/{model++}
 END {print "idx="idx"|kernel="n+0"|first="first"|last="last"|version="version+0"|model="model+0}'
 sleep .3
done
INNER
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
