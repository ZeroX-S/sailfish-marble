#!/bin/sh
# User-requested light sensor work. Bounded sampling only, no session or device changes.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
b=$(cat /proc/sys/kernel/random/boot_id)
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ]
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 1200000 ]
[ "$(id -u defaultuser)" = 100000 ] && [ "$(cat /sys/class/remoteproc/remoteproc0/name)" = slpi ]
[ "$(cat /sys/class/remoteproc/remoteproc0/state)" = running ]
echo "ARCHIVE_SHA  $PROBE"|sha256sum -c -
sha256sum -c - <<'PINS'
797ac072eb0838e10daf5b5784999fabe352140bb58cbd3fc3a602315fc1c185  /usr/sbin/sensorfwd
2bdef16d2bc82ea169c67aa99aa2e298227f114f711496146faae6309194179c  /usr/lib64/sensord-qt5/libalssensor-qt5.so
7bb3f8784aab49fcd04beaa392dee253ab97d1c0d5cfa2074e6cef13bcb0b89f  /usr/lib64/marble-als/libalssensor-qt5.so
d39fb197416a21ecaa15de0cbef0d5ca14c2e0cfa6ae2e751dbbec3fa56e8812  /usr/bin/systemd-socket-activate
PINS
ids(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
 for app in sensorfwd mce dsme-server pulseaudio lipstick usb_moded;do echo "$app=$(pidof "$app")";done
 for u in marble-halium-sensor-hal marble-halium-sensor-registry sensorfwd;do
  echo "service=$u|$(systemctl show "$u" -p MainPID -p ActiveState -p NRestarts|tr '\n' '|')"
 done
 stat -c 'socket=%n|inode=%i' /run/sensord.sock /run/dbus/system_bus_socket
 echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 echo "failures=$(systemctl --failed --no-legend|wc -l)"
}
before=$(ids);echo "$before"
bb=/usr/libexec/marble-official/busybox
w=$(mktemp -d /run/marble-als-live.XXXXXXXX)
case "$w" in /run/marble-als-live.????????) ;;*)exit 12;;esac
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 [ ! -e "$w/view/usr" ] && [ ! -e "$w/test-rpm/root" ] || exit 84
 rm -rf -- "$w" ||rc=85
 after=$(ids);echo "$after"
 [ "$before" = "$after" ] ||rc=86
 [ ! -e "$w" ] && [ "$b" = "$(cat /proc/sys/kernel/random/boot_id)" ] || rc=87
 [ ! -e /run/marble-als/light.sock ] ||rc=88
 echo "cleanup=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 2' HUP TERM INT
cd "$w"
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
echo "run=$(basename "$w")"
"$bb" timeout -k 3 22 unshare --mount --propagation private --net --ipc --pid --fork --kill-child sh ./transaction.sh
[ ! -e test-rpm/root ] ||exit 85
sha256sum -c - <<'CANDIDATES'
5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96  libalssensor-qt5.so
b9c2ec3a7350d16e16a192ec6c0ffdf32bd6fb86de4f4132314e7d468100a560  libqtsensors_sensorfw.so
CANDIDATES
"$bb" timeout -k 3 45 unshare --mount --propagation private --ipc --pid --fork --kill-child sh ./outer.sh

