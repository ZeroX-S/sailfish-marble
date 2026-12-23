# These fixtures use existing unit names solely to make status queries.
# PIDs used to exercise the exit paths belong to this transaction.
set -eu
case "$PWD" in /run/mbl-sup.????????) ;;*)exit 10;;esac
pick(){
 set -- /sys/fs/cgroup/system.slice/"$1-"*.service
 [ "$#" = 1 ] && [ -d "$1" ] ||exit 31
 echo "${1##*/}"
}
role=$1
run=$2
slot1=$(pick marble-qcril-slot1)
slot2=$(pick marble-qcril-slot2)
netmgr_unit=$(pick marble-qcril-netmgr)
oem_tftp_unit=$(pick marble-halium-tftp)
netd_unit=$(pick marble-qcril-netd)
[ "$run" != optional ] ||netd_unit=
provider_unit=$(pick marble-camera-provider)
media_unit=$(pick marble-camera-framework)
unit=$(pick marble-halium-vibrator)
modem=$PWD
stage=$PWD
rmtfs_pid=$3
primary_pid=$3
secondary_pid=$3
netmgr_pid=$3
gnss_pid=$3
location_pid=$3
data_pid=$3
rtp_pid=$3
proxy_pid=$3
release(){
 result=$?
 trap - EXIT HUP INT TERM
 echo "shell_stopped=$role|rc=$result"
 exit "$result"
}
trap release EXIT
trap 'exit 0' TERM
exec 9> "$PWD/marker"
. "./$role.watch"
echo "return_to_stock=$role"
