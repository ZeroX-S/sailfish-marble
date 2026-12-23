# One read-only process per supervisor. No calls to start/stop/reload.
echo "b79429a6f8f1995756e1b7afec615bf6770d4a61af7252b0cfebc040b497d647  $PROBE"|sha256sum -c -
install -m 755 "$PROBE" watcher
cat >shadow <<'SAMPLE'
set -eu
dir=/sys/fs/cgroup/system.slice
pick(){
 set -- "$dir/$1-"*.service
 [ "$#" = 1 ] && [ -d "$1" ] ||exit 42
 echo "${1##*/}"
}
pid_in(){
 cg=$dir/$1/cgroup.procs
 hit=
 for pid in $(cat "$cg");do
  if [ "$2" = qcrilNrd ];then
   [ "$(stat -Lc %d:%i "/proc/$pid/exe" 2>/dev/null||:)" = "$(stat -Lc %d:%i /proc/1445/root/vendor/bin/hw/qcrilNrd)" ] ||continue
  else
   [ "$(cat "/proc/$pid/comm" 2>/dev/null||:)" = "$2" ] ||continue
  fi
  [ -z "$hit" ] ||exit 43
  hit=$pid
 done
 [ -n "$hit" ] ||exit 44
 echo "$hit"
}
left=$(pick marble-qcril-slot1)
right=$(pick marble-qcril-slot2)
net=$(pick marble-qcril-netmgr)
tftp=$(pick marble-halium-tftp)
netd=$(pick marble-qcril-netd)
provider=$(pick marble-camera-provider)
media=$(pick marble-camera-framework)
haptics=$(pick marble-halium-vibrator)
p1=$(pid_in "$left" qcrilNrd)
p2=$(pid_in "$right" qcrilNrd)
pm=$(pid_in "$net" netmgrd)
rmt=$(pid_in marble-halium-modem.service ld-linux-aarch6)
set -- /proc/1445/root/dev/.marble-qcril-*/netmgr/socket/netmgr_connect_socket
[ "$#" = 1 ] && [ -S "$1" ]
socket=$1
state=/sys/class/remoteproc/remoteproc2/state
[ "$(cat /sys/class/remoteproc/remoteproc2/name)" = modem ]
[ "$(cat "$state")" = running ]
for id in 12860 12891 12941;do
 [ "$(awk '{print $4}' /proc/$id/stat)" = 12839 ] && [ "$(cat /proc/$id/comm)" = nsenter ] ||exit 41
done
for id in 12920 12927;do
 [ "$(awk '{print $4}' /proc/$id/stat)" = 12840 ] && [ "$(cat /proc/$id/comm)" = nsenter ] ||exit 41
done
set -- $(cat /proc/12920/task/12920/children /proc/12927/task/12927/children)
[ "$#" = 2 ]
gnss=$1;location=$2
count(){
 echo "t=$(cut -d' ' -f1 /proc/uptime)|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 for service in marble-halium-modem marble-halium-camera marble-halium-vibrator marble-official-ims marble-official-gnss;do
  awk -v s="$service" '$1=="usage_usec"{print "cgroup="s"|us="$2}' "$dir/$service.service/cpu.stat"
 done
 awk '{print "p=" $1 "|start="$22"|self="($14+$15)"|child="($16+$17)}' /proc/1659/stat /proc/8789/stat /proc/1583/stat /proc/12839/stat /proc/12840/stat
}
count
./watcher --parent "$$" --seconds 22 --pid "$rmt" --pid "$p1" --pid "$p2" --pid "$pm" --socket "$socket" --state "$state" --unit "$left" --unit "$right" --unit "$net" --unit "$tftp" --unit "$netd" >modem &
a=$!
./watcher --parent "$$" --seconds 22 --unit "$provider" --unit "$media" >camera &
b=$!
./watcher --parent "$$" --seconds 22 --unit "$haptics" >vibrator &
c=$!
./watcher --parent "$$" --seconds 22 --pid 12860 --pid 12891 --pid 12941 >ims &
e=$!
./watcher --parent "$$" --seconds 22 --pid "$gnss" --pid "$location" >gnss &
g=$!
rc=0
for child in "$a" "$b" "$c" "$e" "$g";do wait "$child" ||rc=$?;done
count
for i in modem camera vibrator ims gnss;do sed "s/^/probe=$i|/" "$i";done
echo "observed=$rc|cpu0=1|period_seconds=22"
exit "$rc"
SAMPLE
"$bb" timeout -k 1 31 taskset -c 0 nice -n 19 sh shadow
