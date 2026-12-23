#!/bin/sh
# Private system bus and configuration. Only minimal Qt, real DeviceInfo,
# and a plugin listing. Never load a physical sensor in this namespace.
set -eu
[ "$$" = 1 ]
case "$PWD" in /run/mbl-channels.????????) ;;*)exit 31;;esac
mount --make-rprivate /
r=$PWD/view
mkdir "$r"
mount -t tmpfs -o mode=0755,size=24m,nosuid,nodev tmpfs "$r"
umask 022
for f in /bin /sbin /lib /lib64 /usr /tmp /home /etc/sensorfw /run/dbus /run/config /run/user /run/profile /run/csd /dev/input /dev/shm /sys /proc /var/lib/sensorfw;do mkdir -p "$r$f";done
for f in /bin /sbin /lib /lib64 /usr;do
 mount --bind "$f" "$r$f"
 mount -o remount,bind,ro,nodev,nosuid "$r$f"
done
for f in /etc/fonts /etc/xdg/qt5 /etc/xdg/QtProject /var/cache/fontconfig /etc/dconf/db;do
 if [ -d "$f" ] && [ ! -L "$f" ];then
   mkdir -p "$r$f"
   mount --bind "$f" "$r$f"
   mount -o remount,bind,ro,nodev,nosuid "$r$f"
 fi
done
mount -t proc -o ro,nosuid,nodev,noexec proc "$r/proc"
for f in zero null random urandom;do touch "$r/dev/$f";mount --bind "/dev/$f" "$r/dev/$f";done
cp /etc/sailfish-release "$r/etc"
cp /etc/sensorfw/primaryuse.conf "$r/etc/sensorfw/"
cp -a /usr/share/csd/settings.d/*.ini "$r/run/csd/"
cp -a /usr/share/marble-halium/sensors/sensorfw-config.d/. "$r/run/config/"
mount --bind "$r/run/csd" "$r/usr/share/csd/settings.d"
mount --bind "$r/run/config" "$r/usr/share/marble-halium/sensors/sensorfw-config.d"
cp qmlscene test.sh control.qml "$r/run/"
chmod 755 "$r/run/qmlscene"
chmod 644 "$r/run/control.qml"
if [ "$1" = trial ];then
 cp test/usr/share/csd/settings.d/93-marble-light-hw-settings.ini "$r/run/profile/"
 cp test/usr/share/marble-halium/sensors/sensorfw-config.d/60-marble-sensors.conf "$r/run/profile/"
fi
printf 'root:x:0:0::/:/bin/sh\ndefaultuser:x:100000:100000::/tmp:/bin/false\n' >"$r/etc/passwd"
printf 'root:x:0:\ndefaultuser:x:100000:\n' >"$r/etc/group"
printf 'passwd: files\ngroup: files\n' >"$r/etc/nsswitch.conf"
echo 818dcdba407549bc9ded6e6288eabd94 >"$r/etc/machine-id"
chmod 755 "$r"/run/csd "$r"/run/config
chmod 644 "$r"/etc/*id "$r"/etc/passwd "$r"/etc/group "$r"/etc/nsswitch.conf
chmod 1777 "$r/tmp"
chown 100000:100000 "$r/run/user"
chmod 700 "$r/run/user"
exec env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/tmp LC_ALL=C chroot "$r" /bin/sh /run/test.sh "$1"
