#!/bin/sh
# Parent creates this private view under a new PID namespace, with no system bus.
set -eu
[ "$$" = 1 ]
case "$PWD" in /run/marble-stage-mon.????????) ;; *)exit 41;;esac
case "$1" in low|pressure|mixed) ;;*)exit 42;;esac
mount --make-rprivate /
r=$PWD/private
mkdir -p "$r"
mount -t tmpfs -o size=24m,nosuid,nodev,mode=0700 tmpfs "$r"
for dir in /usr /bin /sbin /lib /lib64 /proc /sys /tmp /dev /dev/input /dev/shm /etc /etc/dsme /etc/mce /run /run/dbus /run/mce /run/dsme /var/lib/mce /var/lib/dsme;do mkdir -p "$r$dir";done
ln -s ../run "$r/var/run"
for dir in /usr /bin /sbin /lib /lib64;do
 [ -d "$dir" ] && [ ! -L "$dir" ]
 mount --bind "$dir" "$r$dir"
 mount -o remount,bind,ro,nodev,nosuid "$r$dir"
done
mount -t proc -o nosuid,nodev,noexec,ro proc "$r/proc"
for dev in null zero random urandom;do
 touch "$r/dev/$dev"
 mount --bind "/dev/$dev" "$r/dev/$dev"
done
# Never make pressure-trigger writes on the phone. Both files are bytes
# in the disposable tmpfs and have a read-only view at proc paths.
for part in meminfo stalls;do
 case "$part" in meminfo) dst=meminfo;;stalls) dst=pressure/memory;;esac
 touch "$r/run/$part"
 mount --bind "$r/run/$part" "$r/proc/$dst"
 mount -o remount,bind,ro,nosuid,nodev,noexec "$r/proc/$dst"
 [ "$(stat -f -c %T "$r/proc/$dst")" = tmpfs ] || exit 43
done
# For late registration, expose only a private symlink at the correct time.
# Its target remains a read-only binding of the real sysfs source.
expose(){
 name=$1
 src=$2
 target=$r$name
 mkdir -p "$(dirname "$target")"
 touch "$target"
 mount --bind "$src" "$target"
 mount -o remount,bind,ro,nosuid,nodev,noexec "$target"
 [ "$(stat -Lc %d:%i "$target")" = "$(stat -Lc %d:%i "$src")" ]
}
bat=/sys/class/power_supply/qcom-battmgr-bat/temp
mkdir -p "$r/sys/class/power_supply/qcom-battmgr-bat"
expose /run/battery "$bat"
if [ "$1" != low ];then ln -s /run/battery "$r$bat";fi
count=0
for type in /sys/class/thermal/thermal_zone*/type;do
 label=$(cat "$type")
 case "$label" in
  cpu[0-3]-thermal|cpu[4-7]-top-thermal|cpu[4-7]-bottom-thermal|cpu7-middle-thermal)
   count=$((count+1))
   zone=$(dirname "$type")
   if [ "$label:$1" = cpu0-thermal:low ];then
     expose /run/late/type "$type"
     expose /run/late/temp "$zone/temp"
   else
     expose "$type" "$type"
     expose "$zone/temp" "$zone/temp"
   fi
   if [ "$label" = cpu0-thermal ];then
     echo "$zone" > "$r/run/zone"
     if [ "$1" = pressure ];then
       expose /sys/class/thermal/thermal_zone901/type "$type"
       expose /sys/class/thermal/thermal_zone901/temp "$zone/temp"
     fi
   fi;;
 esac
done
[ "$count" -eq 13 ]
cp /etc/sailfish-release "$r/etc/"
cp /etc/mce/10mce.ini "$r/etc/mce/"
printf '[Modules]\nModules=memnotify;mempressure;marble-mempsi;\n' > "$r/etc/mce/99-monitor.ini"
grep -E '^(dbusproxy|thermalmanager|thermalsensor_generic|marble-thermal|dbusautoconnector)\.so$' /etc/dsme/modules.conf > "$r/etc/dsme/modules.conf"
[ "$(wc -l < "$r/etc/dsme/modules.conf")" = 5 ]
printf 'root:x:0:0::/:/bin/false\n' > "$r/etc/passwd"
printf 'root:x:0:\n' > "$r/etc/group"
printf 'passwd: files\ngroup: files\n' > "$r/etc/nsswitch.conf"
echo 818dcdba407549bc9ded6e6288eabd94 > "$r/etc/machine-id"
echo "$1" > "$r/run/marble-test-only"
cp query drop "$r/run/"
chmod 700 "$r/run/drop"
echo "scope=ram|mode=$1|cpu_zones=$count|thermal=real-readonly|psi=fixture|mem=fixture"
exec chroot "$r" /run/drop

