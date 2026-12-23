set -eu
for u in /sys/fs/cgroup/system.slice/marble-qcril-* /sys/fs/cgroup/system.slice/marble-halium-modem.service /sys/fs/cgroup/system.slice/marble-official-gnss.service;do
 echo "unit=${u##*/}"
 for pid in $(cat "$u/cgroup.procs");do
  if [ -r "/proc/$pid/comm" ];then echo "$pid $(cat /proc/"$pid"/comm)";fi
 done
done
for s in /usr/share/marble-halium/vibrator/phone-vibrator-probe.sh /usr/libexec/marble-halium-modem/modem-radio.sh;do
 rpm -qf --qf '%{NEVRA}|%{SHA1HEADER}\n' "$s"
 grep -E '(^[ ]*netmgr_pid=|^    while systemctl is-active|^slot1=|^slot2=|^    unit=|^unit=|^stage=)' "$s" |tail -8
done
