#!/bin/sh
# Passive package, bus and runtime ownership inventory. No device operations.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b"
printf 'installed=';rpm -qa |wc -l
echo =devices
for dir in /sys/bus/*/devices; do
 [ -d "$dir" ] || continue
 bus=${dir%/*}; bus=${bus##*/}
 for f in "$dir"/*; do
  [ -d "$f" ] || continue
  dev=${f##*/}
  case "$bus" in usb|net|bluetooth|scsi*|mmc|mdio_bus) dev=redacted;;esac
  driver=none
  if [ -L "$f/driver" ]; then driver=$(readlink "$f/driver");driver=${driver##*/};fi
  module=none
  if [ -L "$f/driver/module" ]; then module=$(readlink "$f/driver/module");module=${module##*/};fi
  compatible=none
  if [ -f "$f/of_node/compatible" ];then compatible=$(tr '\000' ',' < "$f/of_node/compatible" |cut -c1-145);fi
  printf 'device|%s|%s|%s|%s|%s\n' "$bus" "$dev" "$driver" "$module" "$compatible"
 done
done
echo =deferred
[ ! -r /sys/kernel/debug/devices_deferred ] || head -100 /sys/kernel/debug/devices_deferred
echo =modules
awk '{print "module|"$1"|"$3"|"$5}' /proc/modules
echo =services
systemctl list-units --all --no-legend --no-pager --plain --type=service | awk '$1 ~ /^(marble-|droid-|lxc|dsme|mce|usb-moded|connman|bluetooth|sailfish-fpd|ofono|nfcd|sensorfwd|geoclue|ngfd|display|dbus|sshd|sailjail|timed|statefs|buteo)/ {print "service|"$1"|"$2"|"$3"|"$4}'
echo =official
rpm -qa --qf '%{NAME}\n' |sort |grep -E '^(adaptation-marble-|droid-|libhybris|qt5-qpa-hwcomposer|hybris-|geoclue-provider-hybris|dsme$|mce$|sensorfw-|usb-moded$|lxc$|buteo-mtp-qt5|ofono$|bluez5$|nfcd$|jolla-camera$|jolla-keyboard$|sailfish-fpd$|sailjail$|jolla-settings-system$|qt5-qtsensors-plugin-sensorfw|sailfish-version$)' |while read -r pkg;do
 status=0;out=$(rpm -V --noscripts "$pkg" 2>&1) || status=$?
 printf 'verify|%s|%s\n' "$pkg" "$status"
 if [ -n "$out" ];then printf '%s\n' "$out" | grep -vE '/home/|ssh|private' |head -18;fi
done
echo =applications
for f in /usr/share/applications/*.desktop;do
 [ -f "$f" ] || continue
 file=${f##*/}
 case "$file" in *.desktop) ;; *) continue;;esac
 exec_name=$(awk -F= '$1=="Exec" {split($2,x," ");print x[1];exit}' "$f")
 case "$exec_name" in /*) if [ -x "$exec_name" ];then ok=ok;else ok=missing;fi;; *) if command -v "$exec_name" >/dev/null 2>&1; then ok=ok;else ok=indirect;fi;;esac
 jail=no;grep -q '^\[X-Sailjail\]' "$f" && jail=yes
 hidden=no;grep -Eq '^(Hidden|NoDisplay)=true' "$f" && hidden=yes
 printf 'desktop|%s|%s|%s|%s\n' "$file" "$ok" "$jail" "$hidden"
done
echo "end_boot=$(cat /proc/sys/kernel/random/boot_id)"
