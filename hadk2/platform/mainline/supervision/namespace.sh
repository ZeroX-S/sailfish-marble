# Verify the drop-in files, then take only the ready-state loops from
# the exact installed scripts. Never execute the full service wrappers.
set -eu
case "$PWD" in /run/mbl-sup.????????) ;; *)exit 20;;esac
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
mount --make-rprivate /
mount --bind /usr/libexec "$PWD/lower"
mount -t overlay -o "ro,lowerdir=$PWD/root/usr/libexec:$PWD/lower" overlay /usr/libexec
p=/usr/libexec/marble-supervise
[ "$(findmnt -nro FSTYPE --target "$p")" = overlay ]
for service in modem camera vibrator ims gnss;do
 case "$service" in
  modem) unit=marble-halium-modem;body=modem-start;;
  camera|vibrator) unit=marble-halium-$service;body=$service-body;;
  ims|gnss) unit=marble-official-$service;body=$( [ "$service" = ims ] && echo start-official-ims.sh ||echo start-gnss.sh );;
 esac
 [ "$(cat "root/usr/lib/systemd/system/$unit.service.d/85-marble-watch.conf")" = "$(printf '[Service]\nExecStart=\nExecStart=/bin/sh %s/run %s' "$p" "$service")" ]
 sha256sum -c "$p/$service.sha256" >/dev/null
 [ "$(grep -c '^ExecStart=' "/etc/systemd/system/$unit.service")" = 1 ]
 [ "$(systemctl show "$unit" -p FragmentPath --value)" = "/etc/systemd/system/$unit.service" ]
 sed -n '/# Begin Marble passive supervision/,/# End Marble passive supervision/p' "$p/$body" >"$service.watch"
 grep -Fq "$p/watcher --parent" "$service.watch"
 grep -Fq 'wait "$marble_monitor_pid" || :' "$service.watch"
 # The loop under test can only run read-only status commands.
 if grep -E 'kill |systemctl|exec |insmod|rm |mount |trap ' "$service.watch";then exit 27;fi
 grep -q 'while ' "$p/$body"
 echo "verified=$service|selection=complete|source=matched"
done
sha256sum -c fragments
sh -n "$p/run"
sh select.sh
# Observe only known service PIDs. Disable external communication in state
# simulations by using local temporary regular files and disposable peers.
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
sh run-cases.sh
