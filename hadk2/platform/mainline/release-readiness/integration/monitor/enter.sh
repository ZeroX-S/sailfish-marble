#!/bin/sh
set -eu
[ "$$" -eq 1 ]
case "$PWD" in /run/marble-observe.????????) ;; *) exit 40;;esac
mount --make-rprivate /
r=$PWD/private
mkdir -p "$r"
mount -t tmpfs -o size=32m,nosuid,nodev,mode=0700 tmpfs "$r"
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
# Bind only measured labels and temperatures. Hide every other sysfs path.
expose(){
 f=$1
 mkdir -p "$r${f%/*}"
 touch "$r$f"
 mount --bind "$f" "$r$f"
 mount -o remount,bind,ro,nosuid,nodev,noexec "$r$f"
}
expose /sys/class/power_supply/qcom-battmgr-bat/temp
count=0
for type in /sys/class/thermal/thermal_zone*/type;do
 label=$(cat "$type")
 case "$label" in
  cpu[0-3]-thermal|cpu[4-7]-top-thermal|cpu[4-7]-bottom-thermal|cpu7-middle-thermal)
   count=$((count+1))
   expose "$type"
   expose "${type%/*}/temp";;
 esac
done
[ "$count" -eq 13 ]
case "$1" in
 old) provider=$PWD/v1.so;;
 live|missing) provider=/usr/lib64/mce/modules/marble-mempsi.so;;
 fixed|fixed-missing) provider=$PWD/v2.so;;
 *) exit 49;;
esac
mod=$r/usr/lib64/mce/modules/marble-mempsi.so
if [ "$1" != live ] && [ "$1" != missing ];then
 mount --bind "$provider" "$mod"
 mount -o remount,bind,ro,nosuid,nodev "$mod"
fi
echo "provider=$1|$(sha256sum "$mod"|cut -d' ' -f1)"
# Negative control only removes one path in the test view.
if [ "$1" = missing ] || [ "$1" = fixed-missing ];then
 f=$(grep -lFx cpu0-thermal "$r"/sys/class/thermal/thermal_zone*/type)
 umount "${f%/*}/temp";rm "${f%/*}/temp"
fi
# Re-expose the kernel's per-file PSI monitor, without allowing writable
# /proc/sys or the production dbus socket. The only writes are ephemeral,
# file-descriptor-scoped PSI triggers. Never induce memory pressure.
mount --bind /proc/pressure/memory "$r/proc/pressure/memory"
cp /etc/sailfish-release "$r/etc/"
cp /etc/mce/10mce.ini "$r/etc/mce/"
printf '[Modules]\nModules=memnotify;mempressure;marble-mempsi;\n' > "$r/etc/mce/99-monitor.ini"
grep -E '^(dbusproxy|thermalmanager|thermalsensor_generic|marble-thermal|dbusautoconnector)\.so$' /etc/dsme/modules.conf > "$r/etc/dsme/modules.conf"
[ "$(wc -l < "$r/etc/dsme/modules.conf")" -eq 5 ]
printf 'root:x:0:0::/:/bin/false\n' > "$r/etc/passwd"
printf 'root:x:0:\n' > "$r/etc/group"
printf 'passwd: files\ngroup: files\n' > "$r/etc/nsswitch.conf"
echo 818dcdba407549bc9ded6e6288eabd94 > "$r/etc/machine-id"
echo "$1" > "$r/run/marble-test-only"
cp query drop psi-fd "$r/run/"
chmod 700 "$r/run/drop"
echo "isolation=private|pid1=$$|view=$1|cpu_zones=$count|sysfs=read-only"
exec chroot "$r" /run/drop
