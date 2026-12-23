#!/bin/sh
# Read only. Check what actually watches each hardware provider, regardless
# of whether the installed overrides have entered the system manager.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot|android=$(lxc-info -n android -pH)"
[ "$(rpm -q --qf '%{NEVRA}|%{SHA1HEADER}' adaptation-marble-service-watch)" = 'adaptation-marble-service-watch-0.1-1.aarch64|06aaf92cb694674924254ddaade10a61d25fe93a' ]
rpm -V --noscripts adaptation-marble-service-watch adaptation-marble-ims-events
rpm -e --test --noscripts --notriggers adaptation-marble-service-watch
base=/usr/libexec/marble-supervise
bb=/usr/libexec/marble-official/busybox
expected=$(stat -Lc %d:%i "$base/watcher")
echo "fingerprint=$(rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum|cut -c1-64)"
echo "clock_hz=$(getconf CLK_TCK)"
live=0
for role in modem camera vibrator ims gnss;do
 case "$role" in
 modem) n=marble-halium-modem;min=8;max=9;;
 camera) n=marble-halium-camera;min=2;max=2;;
 vibrator) n=marble-halium-vibrator;min=1;max=1;;
 ims) n=marble-official-ims;min=3;max=3;;
 gnss) n=marble-official-gnss;min=2;max=2;;
 esac
 "$bb" sha256sum -s -c "$base/$role.sha256"
 svc="$n.service"
 p=$(systemctl show "$svc" -p MainPID --value)
 [ "$p" -gt 1 ]
 tick=$(awk '{print $22}' "/proc/$p/stat")
 active=$(systemctl show "$svc" -p ActiveState --value)
 restart=$(systemctl show "$svc" -p NRestarts --value)
 [ "$active" = active ] && [ "$restart" = 0 ] ||exit 21
 drop=/usr/lib/systemd/system/$svc.d/85-marble-watch.conf
 [ "$(cat "$drop")" = "$(printf '[Service]\nExecStart=\nExecStart=/bin/sh %s/run %s' "$base" "$role")" ]
 current=0
 case "$(systemctl show "$svc" -p DropInPaths --value)" in *"$drop"*)current=1;;esac
 hits=0;fds=0
 for id in $(cat "/proc/$p/task/$p/children");do
  [ "$(stat -Lc %d:%i "/proc/$id/exe" 2>/dev/null||:)" = "$expected" ] ||continue
  [ "$(awk '{print $4}' "/proc/$id/stat")" = "$p" ] && cmp /proc/"$id"/cgroup /proc/"$p"/cgroup ||exit 22
  for file in /proc/"$id"/fd/*;do
   [ "$(readlink "$file" ||:)" != 'anon_inode:[pidfd]' ] ||fds=$((fds+1))
  done
  hits=$((hits+1))
 done
 state=legacy
 if [ "$hits" = 1 ];then
  [ "$fds" -ge "$min" ] && [ "$fds" -le "$max" ] ||exit 23
  state=watcher;live=$((live+1))
 elif [ "$hits" -gt 1 ];then exit 24
 elif tr '\000' '\n' </proc/"$p"/cmdline|grep -Fq "$base/";then state=fallback
 fi
 echo "role=$role|pid=$p|ticks=$tick|service=$active|restarts=$restart|override_loaded=$current|actual=$state|pidfds=$fds"
done
for n in ofono connman marble-ims-ipv6-policy;do
 p=$(systemctl show "$n" -p MainPID --value)
 echo "service=$n|pid=$p|ticks=$(awk '{print $22}' /proc/"$p"/stat)"
done
echo "routes=$(ip -o -6 route show table all proto 242|wc -l)|rules=$(ip -o -6 rule show|grep -c 'proto 242'||:)"
for i in /run/mbl-sup.* /run/marble-idle.* /run/marble-alscc.* /sys/kernel/debug/tracing/instances/marble-idle.* /sys/fs/cgroup/system.slice/marble-supervise-check-*;do [ ! -e "$i" ] && [ ! -L "$i" ] ||exit 31;done
echo "service_watches=$live|pending=$((5-live))|failures=$(systemctl --failed --no-legend|wc -l)|temporary=0|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|suspend=$(cat /sys/power/suspend_stats/success)"
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "${EXPECT_LOADED:-0}" != 1 ] || [ "$live" = 5 ]
