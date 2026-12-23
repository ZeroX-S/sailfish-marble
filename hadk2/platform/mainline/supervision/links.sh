#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
rpm -q --qf '%{NEVRA}|%{SHA1HEADER}\n' adaptation-marble-halium-official-std adaptation-marble-halium-camera adaptation-marble-halium-modem adaptation-marble-halium-vibrator systemd systemd-libs ||:
for p in /lib64/libsystemd.so.0 /usr/lib64/libsystemd.so.0 /lib64/libglib-2.0.so.0 /usr/lib64/libgio-2.0.so.0 /usr/libexec/marble-official/marble-halium-modem/modem-start /usr/share/marble-halium/camera/phone-android-camera3.sh /usr/share/marble-halium/vibrator/phone-vibrator-probe.sh;do
 [ ! -f "$p" ]|| { sha256sum "$p";rpm -qf "$p"||:; }
done
for s in marble-halium-modem marble-halium-vibrator marble-halium-camera;do
 unit=$s.service
 echo "unit=$unit"
 pid=$(systemctl show "$unit" -p MainPID --value)
 for key in User Group RootDirectory NoNewPrivileges PrivateNetwork PrivateTmp PrivateDevices ProtectSystem WatchdogUSec StartLimitAction Type Requires;do 
  echo "$key=$(systemctl show "$unit" -p "$key" --value)"
 done
 for p in /usr/share/marble-halium/camera/phone-android-camera3.sh /usr/share/marble-halium/vibrator/phone-vibrator-probe.sh /usr/libexec/marble-halium-modem/modem-radio.sh;do
  if [ -f "/proc/$pid/root$p" ];then sha256sum "/proc/$pid/root$p";fi
 done
 for kid in $(cat /proc/"$pid"/task/"$pid"/children);do
   [ ! -e /proc/"$kid"/comm ] ||echo "child=$(cat /proc/"$kid"/comm)"
 done
done
for f in /sys/fs/cgroup/system.slice/marble-*.service;do
 u=${f##*/}
 case "$u" in marble-qcril-*|marble-camera-*|marble-halium-vibrator-*|marble-halium-tftp-*)echo "transient=$u|main=$(systemctl show "$u" -p MainPID --value)|active=$(systemctl show "$u" -p ActiveState --value)";;esac
done
echo "socket_count=$(ls -1 /proc/1445/root/dev/.marble-qcril-*/netmgr/socket/netmgr_connect_socket 2>/dev/null |wc -l)"
for f in /sys/class/remoteproc/remoteproc*; do echo "subsystem=${f##*/}|$(cat "$f/name")|$(cat "$f/state")";done
for k in rmtfs qcrilNrd netmgrd;do echo "primary=$k|pid=$(pidof "$k"||:)";done
cat /proc/1659/status|grep -E 'NoNewPrivs|Seccomp|CapEff'
ls /usr/libexec/marble-official/marble-halium-vibrator/ /usr/libexec/marble-official/marble-halium-modem/ |head -13
