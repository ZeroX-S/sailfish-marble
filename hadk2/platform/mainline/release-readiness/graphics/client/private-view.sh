#!/bin/sh
# An unshared root for a disposable calculator instance and its own v3 server.
# No real session socket, user home, clipboard, input, microphone or sound sink.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
case "$PWD" in /run/marble-gpu.????????) ;;*)exit 41;;esac
[ "$$" = 1 ] && [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ] ||exit 45
mount --make-rprivate /
r=$PWD/calc-root
[ ! -e "$r" ] && [ ! -L "$r" ]
mkdir "$r"
mount -t tmpfs -o mode=0755,size=96m,nosuid tmpfs "$r"
umask 022
mkdir -p "$r"/home "$r"/root "$r"/sys "$r"/var/tmp "$r"/var/cache "$r"/run/private "$r"/run/test "$r"/usr "$r"/etc "$r"/proc "$r"/dev/dma_heap "$r"/dev/shm "$r"/tmp
chmod 1777 "$r/tmp" "$r/dev/shm" "$r/var/tmp"
ro(){
 [ -d "$1" ] && [ ! -L "$1" ] ||exit 46
 mkdir -p "$r$1"
 mount --bind "$1" "$r$1"
 mount -o remount,bind,ro,nodev,nosuid "$r$1"
}
for part in /bin /sbin /lib /lib64 /usr;do ro "$part";done
for part in /etc/fonts /etc/xdg/QtProject /etc/dconf/db /etc/dconf/profile /etc/xdg/qt5 /var/cache/fontconfig;do
 if [ -d "$part" ] && [ ! -L "$part" ];then ro "$part";fi
done
mount -t overlay -o "ro,nodev,nosuid,lowerdir=$PWD/test-root/usr/libexec:/usr/libexec" overlay "$r/usr/libexec"
mount -t proc -o ro,nosuid,noexec,nodev proc "$r/proc"
for n in null zero random urandom kgsl-3d0 dma_heap/system;do
 [ -c "/dev/$n" ] && [ ! -L "/dev/$n" ] ||exit 47
 touch "$r/dev/$n";mount --bind "/dev/$n" "$r/dev/$n"
done
cp /etc/sailfish-release "$r/etc/"
printf 'root:x:0:0::/root:/bin/false\ndefaultuser:x:100000:100000::/run/private:/bin/false\n' > "$r/etc/passwd"
printf 'root:x:0:\ndefaultuser:x:100000:\n' > "$r/etc/group"
printf '818dcdba407549bc9ded6e6288eabd94\n' > "$r/etc/machine-id"
printf 'user-db:user\nsystem-db:vendor\n' > "$r/etc/isolated-profile"
touch "$r/run/data-free-test"
cp calc-server "$r/run/"
cp app.sh "$r/run/"
chmod 755 "$r"/run/calc-server
chmod 644 "$r"/run/app.sh "$r"/etc/passwd "$r"/etc/group "$r"/etc/machine-id "$r"/etc/isolated-profile "$r"/etc/sailfish-release
chmod 755 "$r"/etc/dconf "$r"/etc/xdg "$r"/run "$r"/dev "$r"/etc
chmod 700 "$r/run/private" "$r/run/test"
chown 100000:100000 "$r/run/private" "$r/run/test"
umask 077
echo "isolation=calculation|cpu=0|net=lo|home=temporary|host_display=absent|audio_nodes=0|input_nodes=0"
env -i LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin chroot "$r" /bin/sh /run/app.sh "$1"
for num in 0 1 2 3 4;do
 path=$r/run/test/$num.pgm
 if [ -e "$path" ];then
    [ ! -L "$path" ] && [ -f "$path" ] && [ "$(stat -c %u:%s "$path")" = 100000:2592017 ]
    cp "$path" "$PWD/samples/$1-$num.pgm"
 fi
done

if [ -f "$r/run/test/cover-0.pgm" ];then
 for num in 0 1 2 3 4;do
    f=$r/run/test/cover-$num.pgm
    [ -f "$f" ] && [ ! -L "$f" ] && [ "$(stat -c %u:%s "$f")" = 100000:332895 ]
    cp "$f" "$PWD/samples/$1-c$num.pgm"
 done
fi
