#!/bin/sh
# Use explicit boot and transport selectors. No raw log messages leave awk.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot|kernel=$(uname -r)"
/usr/libexec/marble-official/busybox timeout -k 1 30 taskset -c 0 nice -n 19 sh -eu <<'INNER'
boot=$(tr -d '\n-' </proc/sys/kernel/random/boot_id)
summary(){
 label=$1;shift
 journalctl "$@" --no-pager -o export |awk -v tag="$label" '
 /^__MONOTONIC_TIMESTAMP=[0-9]+$/ {split($0,x,"=");ts=x[2]+0;if(!n++||ts<min)min=ts;if(ts>max)max=ts}
 /^__REALTIME_TIMESTAMP=[0-9]+$/ {split($0,x,"=");rt=int(x[2]/1000000);if(prev && rt<prev-1)back++;if(prev && rt>prev+120)jump++;prev=rt}
 /^_SOURCE_MONOTONIC_TIMESTAMP=[0-9]+$/ {split($0,x,"=");t=x[2]+0;if(!orig++||t<low)low=t;if(t>high)high=t}
 /^MESSAGE=Linux version /{version++}
 /^MESSAGE=Machine model: Marble/{model++}
 /^MESSAGE=.*([Kk][Gg][Ss][Ll].*AHB|AHB.*[Kk][Gg][Ss][Ll])/{ahb++}
 /^MESSAGE=.*[Mm]issed [0-9]+ kernel messages/{lost++}
 /^MESSAGE=.*[bB]uffer overrun/{overrun++}
 /^MESSAGE=.*[Ff]lush.*(journal|[0-9]+ entries)/{flush++}
 /^MESSAGE=.*[Ss]uppressed [0-9]+ messages/{sup++}
 END {printf "segment=%s|n=%d|receive=%.0f,%.0f|original=%d|source=%.0f,%.0f|version=%d|model=%d|ahb=%d|missed=%d|overrun=%d|flush=%d|suppression=%d|back=%d|jump=%d\n",tag,n,min,max,orig,low,high,version,model,ahb,lost,overrun,flush,sup,back,jump}'
}
summary kernel "_BOOT_ID=$boot" _TRANSPORT=kernel
summary manager "_BOOT_ID=$boot" SYSLOG_IDENTIFIER=systemd-journald
summary manager-pid "_BOOT_ID=$boot" "_PID=$(pidof systemd-journald)"
summary init "_BOOT_ID=$boot" _PID=1
i=0
for f in /var/log/journal/*/*.journal;do
 [ -f "$f" ] && [ ! -L "$f" ] ||continue
 i=$((i+1))
 [ "$i" -le 15 ]
 summary "$i" --file="$f" "_BOOT_ID=$boot" _TRANSPORT=kernel
 sleep .15
done
echo "file_count=$i"
INNER
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
