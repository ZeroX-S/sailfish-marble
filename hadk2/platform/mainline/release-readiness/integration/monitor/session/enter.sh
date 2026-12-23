#!/bin/sh
# Parent creates this private view under a new PID namespace, with no system bus.
set -eu
[ "$$" = 1 ]
case "$PWD" in /run/marble-power-cycle.????????) ;; *)exit 41;;esac
case "$1" in quick|expiry|fixed|post|repair) ;;*)exit 42;;esac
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
count=0
for type in /sys/class/thermal/thermal_zone*/type;do
 label=$(cat "$type")
 case "$label" in
  cpu[0-3]-thermal|cpu[4-7]-top-thermal|cpu[4-7]-bottom-thermal|cpu7-middle-thermal)
   count=$((count+1))
   zone=$(dirname "$type")
   if [ "$label" = cpu0-thermal ];then
     expose /run/controlled/type "$type"
     expose /run/controlled/temp "$zone/temp"
     echo "$zone" > "$r/run/zone"
     ln -s /run/controlled "$r$zone"
   else
     expose "$type" "$type"
     expose "$zone/temp" "$zone/temp"
   fi;;
 esac
done
[ "$count" -eq 13 ]
cp /etc/sailfish-release "$r/etc/"
grep -E '^(heartbeat|iphb|dbusproxy|thermalmanager|thermalsensor_generic|marble-thermal|dbusautoconnector)\.so$' /etc/dsme/modules.conf > "$r/etc/dsme/modules.conf"
[ "$(wc -l < "$r/etc/dsme/modules.conf")" = 7 ]
printf 'root:x:0:0::/:/bin/false\n' > "$r/etc/passwd"
printf 'root:x:0:\n' > "$r/etc/group"
printf 'passwd: files\ngroup: files\n' > "$r/etc/nsswitch.conf"
echo 818dcdba407549bc9ded6e6288eabd94 > "$r/etc/machine-id"
echo "$1" > "$r/run/marble-test-only"
if [ -e observer.so ];then
 cp observer.so "$r/run/observer.so"
 touch "$r/run/update"
 mount -o bind "$r/run/observer.so" "$r/run/update"
 mount -o remount,bind,ro,nosuid,nodev "$r/run/update"
 mount --bind "$r/run/update" "$r/usr/lib64/dsme/marble-thermal.so"
 mount -o remount,bind,ro,nosuid,nodev "$r/usr/lib64/dsme/marble-thermal.so"
 [ "$(stat -Lc %d:%i "$r/run/observer.so")" = "$(stat -Lc %d:%i "$r/usr/lib64/dsme/marble-thermal.so")" ]
fi
cp query drop "$r/run/"
chmod 700 "$r/run/drop"
echo "scope=ram|mode=$1|cpu_zones=$count|thermal=real-readonly|bus=private|power=absent"
exec chroot "$r" /run/drop

