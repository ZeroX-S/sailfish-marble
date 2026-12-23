#!/bin/sh
# No clear, write, cursor manipulation, service restart, or log text transfer.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
bb=/usr/libexec/marble-official/busybox
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)|arch=$(uname -m)|os=5.3.0.26"
date -u +%FT%TZ
echo "uptime=$(cut -d' ' -f1 /proc/uptime)"
"$bb" timeout -k 1 4 ssu status |grep -iE 'model|domain|release' ||:
rpm -q --qf 'installed=%{NEVRA}|%{SHA1HEADER}\n' systemd adaptation-marble-boot-history adaptation-marble-boot-feedback adaptation-marble-native-aw88263s
rpm -V --noscripts adaptation-marble-boot-history
for k in lipstick pulseaudio mce dsme-server sensorfwd systemd-journald;do
 pid=$(pidof "$k")
 echo "process=$k|pid=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)"
done
for name in systemd-journald.service marble-boot-history.timer marble-boot-history.path marble-boot-history.service marble-boot-feedback.service;do
 record=$(systemctl show "$name" -p ExecMainStartTimestampMonotonic -p ActiveEnterTimestampMonotonic -p SubState -p ActiveState -p Result -p NRestarts -p MainPID)
 echo "service=$name|$(echo "$record"|tr '\n' '|')"
done
for f in /etc/systemd/journald.conf /usr/lib/systemd/journald.conf.d/*.conf /etc/systemd/journald.conf.d/*.conf /run/systemd/journald.conf.d/*.conf;do
 [ -f "$f" ] ||continue
 awk -v path="$f" '/^(Storage|RateLimit|MaxLevelStore|RuntimeMaxUse|SystemMaxUse|ForwardToKMsg|ReadKMsg|SplitMode)/{print "setting="path"|"$0}' "$f"
done
for f in /run/log/journal /var/log/journal;do
 if [ -d "$f" ];then
  echo "journal=$f|type=$(findmnt -nro FSTYPE --target "$f")|files=$(find "$f" -name '*.journal'|wc -l)"
 fi
done
command -v dmesg
"$bb" zcat /proc/config.gz |grep -E '^CONFIG_(LOG_BUF_SHIFT|LOG_CPU_MAX_BUF_SHIFT|PRINTK_TIME|PRINTK)='
tr ' ' '\n' </proc/cmdline|grep -E '^(log_buf_len|loglevel|printk.time|printk.devkmsg|quiet)(=|$)' ||:
"$bb" timeout -k 1 13 taskset -c 0 nice -n 19 sh -eu <<'INNER'
bb=/usr/libexec/marble-official/busybox
for src in dmesg short;do
 case "$src" in
  dmesg) dmesg;;
  short) journalctl --no-pager -b -k -o short-monotonic;;
 esac |awk -v source="$src" '
 /^\[[ ]*[0-9]+[.][0-9]+\]/ {
 split($0,a,"]");sub(/^\[[ ]*/,"",a[1]);t=a[1]
 if(!n++)first=t
 if (t+0<8)early++
 if (t+0 < last+0)out++
 last=t
 if ($0~/Linux version 7[.]2[.]8/)version++
 if ($0~/Machine model.*Marble/)model++
 if ($0~/qcom.*adc.*(error|failed|no channels)/)adc++
 if ($0~/[Kk][Gg][Ss][Ll].*AHB|AHB.*[Kk][Gg][Ss][Ll]/)ahb++
 if ($0~/[Ww]atchdog.*(bark|lockup|hung|timeout)/)dog++
 if ($0~/[Gg]unyah.*[Ww]atchdog/)gun++
 }
 END {print "stream="source"|records="n+0"|first="first"|last="last"|early="early+0"|reordered="out+0"|version="version+0"|model="model+0"|ahb="ahb+0"|adc="adc+0"|dog="dog+0"|gunyah="gun+0}'
done
journalctl --no-pager -b -k -o export |awk -F= '
 /^__MONOTONIC_TIMESTAMP=[0-9]+$/ { if(!total++)first=$2;last=$2 }
 /^_SOURCE_MONOTONIC_TIMESTAMP=[0-9]+$/ { if(!n++)orig=$2;end=$2;if($2+0<8000000)early++;if($2+0<lo+0)reord++;lo=$2 }
 /^_TRANSPORT=kernel$/ {kernel++}
 /^_BOOT_ID=[0-9a-f]+$/ {boots[$2]++}
 END { for (k in boots)count++
 print "journal_clock=us|records="total+0"|first="first"|last="last"|source_records="n+0"|orig="orig"|end="end"|kernel="kernel+0"|early="early+0"|reordered="reord+0"|boots="count+0}'
journalctl --no-pager -b -u systemd-journald.service -o cat |awk '
 /Missed [0-9]+ kernel messages/{for(i=1;i<=NF;i++)if($i=="Missed")miss+=$(i+1);reports++}
 /[Ss]uppressed [0-9]+ messages/{supp++}
 END{print "journald_reports="reports+0"|lost="miss+0"|suppressed_groups="supp+0}'
if [ -r /run/systemd/journal/kernel-seqnum ];then
 echo "journal_sequence=$(od -An -tu8 /run/systemd/journal/kernel-seqnum | tr -d ' \n')"
fi
if [ -r /dev/kmsg ];then
 "$bb" timeout -k 1 2 dd if=/dev/kmsg bs=8192 count=1 iflag=nonblock 2>/dev/null \
 |awk -F '[,;]' 'NR==1&& $2~/^[0-9]+$/ && $3~/^[0-9]+$/ {print "kmsg_first_sequence="$2"|time_us="$3}'
fi
INNER
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|battery=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
