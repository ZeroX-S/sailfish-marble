#!/bin/sh
# Invoked with validated local inputs in an unshared process and mount tree.
set -eu
umask 022
[ "$$" = 1 ] && [ "$(readlink /proc/self/ns/mnt)" != "$1" ] ||exit 21
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ] && grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status ||exit 22
case "$PWD" in /run/mbl-keys.????????) ;;*)exit 23;;esac
mount --make-rprivate /
r=$PWD/root
mkdir "$r"
mount -t tmpfs -o mode=0755,size=128m,nosuid tmpfs "$r"
mkdir -p "$r/home" "$r/root" "$r/sys" "$r/var/tmp" "$r/var/cache" "$r/run/private" "$r/usr" "$r/etc" "$r/proc" "$r/dev/shm" "$r/tmp"
chmod 1777 "$r/tmp" "$r/dev/shm" "$r/var/tmp"
ro(){
 [ -d "$1" ] && [ ! -L "$1" ] ||exit 24
 mkdir -p "$r$1"
 mount --bind "$1" "$r$1"
 mount -o remount,bind,ro,nodev,nosuid "$r$1"
}
for part in /bin /sbin /lib /lib64 /usr;do ro "$part";done
for part in /etc/fonts /etc/xdg/QtProject /etc/dconf/db /etc/dconf/profile /var/cache/fontconfig;do
 if [ -d "$part" ] && [ ! -L "$part" ];then ro "$part";fi
done
mount -t proc -o ro,nosuid,noexec,nodev proc "$r/proc"
for n in null zero random urandom;do
 [ -c "/dev/$n" ] && [ ! -L "/dev/$n" ] ||exit 25
 touch "$r/dev/$n"
 mount --bind "/dev/$n" "$r/dev/$n"
done
cp /etc/sailfish-release "$r/etc/"
printf 'root:x:0:0::/root:/bin/false\ndefaultuser:x:100000:100000::/run/private:/bin/false\n' > "$r/etc/passwd"
printf 'root:x:0:\ndefaultuser:x:100000:\n' > "$r/etc/group"
printf '818dcdba407549bc9ded6e6288eabd94\n' > "$r/etc/machine-id"
touch "$r/run/keyboard-lab"
cp editor Keys.qml "$r/run/"
chmod 755 "$r/run/editor"
chmod 644 "$r/run/Keys.qml"
chown 100000:100000 "$r/run/private"
chmod 700 "$r/run/private"
base=/usr/share/maliit/plugins/com/jolla
share=$r$base
[ ! -e "$r/dev/input" ] && [ ! -e "$r/dev/snd" ] && [ ! -e "$r/run/dbus" ] && [ -z "$(ls -A "$r/home")" ]
echo 'view=tmpfs|uid=100000|cpu=0|net=lo|home=fresh|display=minimal|inputs=0|audio=0|dbus=none'
run_editor(){
 echo "run=$1|handler=$(sha256sum "$share/handlers/MarblePinyinInputHandler.qml"|cut -c1-64)"
 env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/run/private XDG_RUNTIME_DIR=/run/private LC_ALL=C \
  QT_LOGGING_TO_CONSOLE=1 QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=minimal QT_IM_MODULE=compose QML_DISABLE_DISK_CACHE=1 QSG_RENDER_LOOP=basic \
  chroot "$r" /usr/sbin/capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c 'cd /run; ulimit -c 0; ulimit -t 9; exec ./editor' 2>&1
}
case "$2" in
  stock) run_editor stock;;
  test)
   chmod 755 handlers
   chmod 644 handlers/MarblePinyinInputHandler.qml handlers/MarbleStroke.js handlers/MarbleStrokeData.js
   mount -t overlay -o "ro,nosuid,nodev,lowerdir=$PWD/handlers:$base/handlers" overlay "$share/handlers"
   run_editor test;;
  rpm) . ./transaction.sh;;
  *) exit 29;;
esac
echo 'editor_done=1'
