#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for n in marble-halium-modem marble-halium-vibrator marble-halium-camera marble-official-ims marble-official-gnss;do
 u=/etc/systemd/system/$n.service
 sha256sum "$u"
 cmd=$(sed -n 's/^ExecStart=//p' "$u")
 echo "command=$cmd"
 cmd=${cmd#/bin/sh }
 rpm -qf --qf '%{NEVRA}|%{SHA1HEADER}\n' "$cmd" ||:
 echo "entries=$(systemctl show "$n" -p ExecStart --value|grep -o 'path=[^ ;]*' |head -1)"
 for f in /etc/systemd/system/$n.service.d/*.conf /usr/lib/systemd/system/$n.service.d/*.conf;do
  if [ -f "$f" ];then echo "drop=$f";grep -E '^ExecStart=|^BindReadOnlyPaths=' "$f" |head -13;fi
 done
done
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
