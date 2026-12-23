#!/bin/sh
# Called as pid 1 in a disposable mount/network/PID namespace on marble.
set -eu
umask 077
case "$PWD" in /run/marble-photo.????????) ;;*)exit 41;;esac
[ "$$" = 1 ] && [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ] ||exit 45
mount --make-rprivate /
r=$PWD/isolated
[ ! -e "$r" ]
mkdir "$r"
mount -t tmpfs -o size=128m,nosuid,mode=0755 tmpfs "$r"
umask 022
mkdir -p "$r"/home "$r"/root "$r"/sys "$r"/run "$r"/usr "$r"/etc "$r"/proc "$r"/dev/shm "$r"/tmp "$r"/var/tmp "$r"/var/cache
chmod 1777 "$r/tmp" "$r/dev/shm" "$r/var/tmp"
ro() {
 [ -d "$1" ] && [ ! -L "$1" ] ||exit 46
 mkdir -p "$r$1"
 mount --bind "$1" "$r$1"
 mount -o remount,bind,ro,nodev,nosuid "$r$1"
}
for dir in /bin /sbin /lib /lib64 /usr;do ro "$dir";done
for dir in /etc/fonts /etc/dconf/db /etc/xdg/QtProject /etc/xdg/qt5 /var/cache/fontconfig;do
 if [ -d "$dir" ] && [ ! -L "$dir" ];then ro "$dir";fi
done
mount -t proc -o ro,nosuid,noexec,nodev proc "$r/proc"
for n in null zero random urandom;do
 [ -c "/dev/$n" ] && [ ! -L "/dev/$n" ]
 touch "$r/dev/$n";mount --bind "/dev/$n" "$r/dev/$n"
done
[ -z "$(ls -A "$r/home")" ] && [ -z "$(ls -A "$r/run")" ]
mkdir "$r/home/index-test" "$r/run/offline" "$r/fixtures"
printf 'user-db:user\nsystem-db:vendor\n' > "$r/etc/isolated-profile"
cp /etc/sailfish-release "$r/etc/"
printf 'root:x:0:0::/root:/bin/false\nindex-test:x:100000:100000::/home/index-test:/bin/false\n' >"$r/etc/passwd"
printf 'root:x:0:\nindex-test:x:100000:\n' >"$r/etc/group"
printf '2dd3d0d7a4524216928e709921bba963\n' >"$r/etc/machine-id"
cat >"$r/run/index.conf" <<'BUS'
<busconfig><type>session</type><listen>unix:path=/run/offline/bus</listen>
<auth>EXTERNAL</auth><policy context="default"><allow user="*"/><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>
BUS
cp job.sh "$r/run/job.sh"
cp pictures/* "$r/fixtures/"
gzip -dc pictures/scene.gz > "$r/run/qmlscene"
echo "870b160a858bb0b7492ee5a65af999cd135197e7a099c1d981ee321265ba3112  $r/run/qmlscene" |sha256sum -c -
chmod 755 "$r/run/qmlscene"
if [ "$(cat pictures/variant)" = candidate ];then
 mkdir "$r/run/gallery-library"
 lib=libnemothumbnailer-qt5.so.1
 cp "rpm-test/usr/lib64/marble-gallery/$lib" "$r/run/gallery-library/$lib"
 chmod 644 "$r/run/gallery-library/$lib"
 (cd "$r/run/gallery-library"; sha256sum -c "$r/fixtures/library.sha256")
else
 [ "$(cat pictures/variant)" = stock ] && [ ! -e gallery.rpm ]
fi
chmod 644 "$r"/fixtures/* "$r/run/job.sh" "$r/run/index.conf"
chmod 700 "$r/home/index-test" "$r/run/offline"
chown 100000:100000 "$r/home/index-test" "$r/run/offline"
umask 077
echo 'private_root=128MiB|home=empty|net=lo|cpu=0|display=none|input=none|audio=none|camera=none'
env -i LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/home/index-test XDG_RUNTIME_DIR=/run/offline \
 chroot "$r" /usr/sbin/capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c 'exec /bin/sh /run/job.sh'
