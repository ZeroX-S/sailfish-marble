#!/bin/sh
# Only the selected engineering profile is eligible for this read-only check.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
b=$(cat /proc/sys/kernel/random/boot_id)
[ "$(uname -r)" = 7.2.8-marble-hadk2 ]
[ "$(cat /run/marble-trial/storage-boot)" = "$b" ]
[ -f /run/marble-hardware ] && [ ! -L /run/marble-hardware ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(id -u defaultuser)" = 100000 ] && [ "$(id -g defaultuser)" = 100000 ]
id -G defaultuser |awk -v mtp="$(getent group mtp|cut -d: -f3)" '{for(i=1;i<=NF;i++)if($i==mtp)seen++} END{exit (seen!=1)}'
[ -L /media/sdcard ] && [ "$(readlink /media/sdcard)" = /run/media/defaultuser ]
[ ! -L /run/media ] && [ ! -L /run/media/defaultuser ]
[ -f /etc/hostname ] && [ ! -L /etc/hostname ] && [ -s /etc/hostname ]
for group in 0 0/late;do
 q=/etc/oneshot.d/$group
 if [ -e "$q" ] || [ -L "$q" ];then
    [ -d "$q" ] && [ ! -L "$q" ] && [ "$(readlink -f "$q")" = "$q" ]
    [ -z "$(find "$q" -maxdepth 1 -type l -print -quit)" ]
 fi
done
[ ! -e /etc/oneshot.d/group.d/mtp ] && [ ! -L /etc/oneshot.d/group.d/mtp ]
[ "$(getcap /usr/bin/timed)" = '/usr/bin/timed cap_sys_time=ep' ]
[ "$(getcap /usr/sbin/mms-engine)" = '/usr/sbin/mms-engine cap_net_admin=ep' ]
[ "$(find /etc/zypp/repos.d -maxdepth 1 -name '*.repo' -type f|wc -l)" = 4 ]
echo "first_run=$b|mtp=1|alias=ready|hostname=set|pending=0|filecaps=2|repo_files=4"
for svc in oneshot-root.service oneshot-root-late.service;do
 systemctl show "$svc" -p Result -p ExecMainStatus -p ExecMainStartTimestampMonotonic -p ExecMainExitTimestampMonotonic -p NRestarts |
  awk -F= -v unit="$svc" '
    {v[$1]=$2;n++}
    END{
       if(n!=5 || v["Result"]!="success" || v["ExecMainStatus"]!="0" || v["NRestarts"]!="0" ||
         v["ExecMainStartTimestampMonotonic"]+0<=0 || v["ExecMainExitTimestampMonotonic"]+0<=v["ExecMainStartTimestampMonotonic"]+0) exit 1
       print "job_unit="unit"|start="v["ExecMainStartTimestampMonotonic"]"|exit="v["ExecMainExitTimestampMonotonic"]"|status=0"
    }'
done
/usr/libexec/marble-official/busybox timeout -k 1 6 journalctl -b -u oneshot-root.service -u oneshot-root-late.service --no-pager -o cat |
 awk '/oneshot: \/etc\/oneshot.d\/0\//{
    if($NF=="FAIL"){bad++}
    if($NF=="OK" && $2~/^\/etc\/oneshot.d\/0\/(late\/)?[a-z0-9.-]+$/) print "job_done="$2
 } END{if(bad)exit 1}'
echo "jobs_end=$(cat /proc/sys/kernel/random/boot_id)"
