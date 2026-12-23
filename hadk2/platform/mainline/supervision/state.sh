#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for n in marble-official-gnss marble-official-ims marble-halium-modem marble-halium-camera marble-halium-vibrator;do
 p=$(systemctl show "$n" -p MainPID --value)
 echo "service=$n|pid=$p"
 for kid in $(cat /proc/"$p"/task/"$p"/children);do
  if [ -r "/proc/$kid/comm" ];then 
   comm=$(cat "/proc/$kid/comm")
   echo "pid=$kid|comm=$comm|children=$(wc -w <"/proc/$kid/task/$kid/children")"
  fi
 done
done
sha256sum /bin/sh
ls -l /bin/sleep
[ ! -d /usr/libexec/marble-supervise ] && echo 'space=unused'
systemctl is-active --quiet marble-halium-modem.service
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
