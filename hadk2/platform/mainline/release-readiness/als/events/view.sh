#!/bin/sh
# SensorFW and clients get a private network and only one read-only directory
# containing the Unix socket. No input devices, Android nodes, uinput or live bus.
set -eu
[ "$$" = 1 ]
case "$PWD" in /run/marble-als-live.????????) ;;*)exit 21;;esac
mount --make-rprivate /
r=$PWD/view
mkdir -p "$r"
mount -t tmpfs -o mode=0755,size=24m,nosuid,nodev tmpfs "$r"
for part in /bin /sbin /lib /lib64 /usr /tmp /home /etc /etc/xdg/QtProject /etc/sensorfw/sensord.conf.d /run /run/user/100000 /run/dbus /run/marble-als /dev/input /dev/shm /sys /proc /var/lib/sensorfw;do mkdir -p "$r$part";done
for part in /bin /sbin /lib /lib64 /usr;do
 [ -d "$part" ] && [ ! -L "$part" ]
 mount --bind "$part" "$r$part"
 mount -o remount,bind,ro,nodev,nosuid "$r$part"
done
mount -t proc -o ro,nosuid,nodev,noexec proc "$r/proc"
for n in zero null random urandom;do touch "$r/dev/$n";mount --bind "/dev/$n" "$r/dev/$n";done
plugin=/usr/lib64/sensord-qt5
mkdir "$r/run/upper" "$r/run/work"
mount -t overlay -o "lowerdir=$r$plugin,upperdir=$r/run/upper,workdir=$r/run/work,nodev,nosuid" overlay "$r$plugin"
cp libmarblealsadaptor-qt5.so "$r$plugin/"
case "$1" in
 stock) :;;
 both|absent) cp libalssensor-qt5.so "$r$plugin/libalssensor-qt5.so";;
 *) cp /usr/lib64/marble-als/libalssensor-qt5.so "$r$plugin/libalssensor-qt5.so";;
esac
mount -o remount,ro,nodev,nosuid "$r$plugin"
case "$1" in
 both|absent|prior)
  client=$r/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so
  mount --bind "$PWD/libqtsensors_sensorfw.so" "$client"
  mount -o remount,bind,ro,nosuid,nodev "$client";;
esac
if [ "$1" != missing ] && [ "$1" != absent ];then
 [ -S "$PWD/io/light.sock" ]
 mount --bind "$PWD/io" "$r/run/marble-als"
 mount -o remount,bind,ro,nodev,nosuid,noexec "$r/run/marble-als"
fi
cp inner.sh light-reader "$r/run/"
cp /etc/sailfish-release "$r/etc/"
cp Sensors.conf "$r/etc/xdg/QtProject/"
printf 'root:x:0:0::/:/bin/sh\ndefaultuser:x:100000:100000::/tmp:/bin/false\n' > "$r/etc/passwd"
printf 'root:x:0:\ndefaultuser:x:100000:\n' >"$r/etc/group"
printf 'passwd: files\ngroup: files\n' >"$r/etc/nsswitch.conf"
echo 818dcdba407549bc9ded6e6288eabd94 > "$r/etc/machine-id"
printf '[plugins]\nalsadaptor=marblealsadaptor\n' > "$r/etc/sensorfw/primaryuse.conf"
printf '[available]\nalssensor=True\n' > "$r/etc/sensorfw/sensord.conf.d/99-als.conf"
chmod 755 "$r/run" "$r/run/light-reader" "$r/etc" "$r/run/user"
chmod 1777 "$r/tmp"
chmod 755 "$r/run/dbus" "$r/etc/xdg" "$r/etc/xdg/QtProject"
chmod 644 "$r/etc/xdg/QtProject/Sensors.conf" "$r/etc/machine-id" "$r/etc/nsswitch.conf" "$r/etc/passwd" "$r/etc/group"
chown 100000:100000 "$r/run/user/100000"
chmod 700 "$r/run/user/100000"
exec env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/tmp LC_ALL=C chroot "$r" /bin/sh /run/inner.sh "$1"

