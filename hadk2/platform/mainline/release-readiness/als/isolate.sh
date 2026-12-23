#!/bin/bash
# Isolated SFOS fixture on the build VM. No handset I/O, production sensors or DBus.
set -euo pipefail
root=$1
d=$(realpath -e "$2")
mode=$3
case "$mode" in stock|patched|no-source|dark|dark-stock) ;; *) exit 2;;esac
[ "$(id -u)" = 0 ]
[ "$root" = /var/lib/marble-hadk/halium-api32/release-5.3.0.26/parity-r1/root ]
if [ "${PRIVATE_STAGE:-0}" != 1 ];then
 t=$(mktemp -d /var/tmp/marble-als-test.XXXXXXXX)
 trap 'rm -rf -- "$t"' EXIT
 env PRIVATE_STAGE=1 timeout -k 3 36 unshare --mount --ipc --net --pid --kill-child --fork bash "$0" "$root" "$d" "$mode" "$t"
 exit
fi
[ "$$" -eq 1 ]
mount --make-rprivate /
t=$4
mkdir "$t"/{upper,work,root}
r=$t/root
mount -t overlay overlay -o "lowerdir=$root,upperdir=$t/upper,workdir=$t/work" "$r"
for sub in dev sys run tmp;do mkdir -p "$r/$sub";mount -t tmpfs -o size=16m tmpfs "$r/$sub";done
mkdir -p "$r"/{proc,dev/input,dev/shm,run/dbus,run/user/100000,tmp,sys/class/thermal,etc/xdg/QtProject,etc/sensorfw/sensord.conf.d}
for f in null zero urandom random;do touch "$r/dev/$f";mount --bind "/dev/$f" "$r/dev/$f";done
mount -t proc proc -o nosuid,nodev,noexec "$r/proc"
echo "797ac072eb0838e10daf5b5784999fabe352140bb58cbd3fc3a602315fc1c185  $r/usr/sbin/sensorfwd"|sha256sum -c -
echo "2bdef16d2bc82ea169c67aa99aa2e298227f114f711496146faae6309194179c  $r/usr/lib64/sensord-qt5/libalssensor-qt5.so"|sha256sum -c -
cp "$d/marble-qt-sensors.conf" "$r/etc/xdg/QtProject/Sensors.conf"
cp "$d/qt-sensors" "$d/fixture.sh" "$r/run/"
if [ "$mode" != stock ] && [ "$mode" != dark-stock ];then cp "$d/libalssensor-qt5.so" "$r/usr/lib64/sensord-qt5/libalssensor-qt5.so";fi
chmod 1777 "$r/tmp"
chown 100000:100000 "$r/run/user/100000"
chmod 700 "$r/run/user/100000"
chmod 755 "$r/run/qt-sensors"
env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C chroot "$r" /bin/sh /run/fixture.sh "$mode"
