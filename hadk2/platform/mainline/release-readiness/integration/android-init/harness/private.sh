#!/bin/sh
set -eu
case "$PWD" in /run/marble-unit-proof.????????) ;;*)exit 73;;esac
[ "$$" = 1 ] && [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ] ||exit 74
mount --make-rprivate /
bb=/usr/libexec/marble-official/busybox
umask 022
mkdir root
r=$PWD/root
mount -t tmpfs -o size=48m,mode=0755,nosuid,nodev tmpfs "$r"
mkdir -p "$r"/usr "$r"/run "$r"/bin "$r"/sbin "$r"/lib "$r"/lib64 "$r"/proc "$r"/dev "$r"/sys "$r"/etc "$r"/tmp "$r"/test
for dir in /bin /sbin /lib /lib64 /usr;do
 mount --bind "$dir" "$r$dir"
 mount -o remount,bind,ro,nosuid,nodev "$r$dir"
done
mount -t proc -o ro,nosuid,noexec,nodev proc "$r/proc"
# Fresh subgroup, containing only this test and its own descendants.
case "$1" in /sys/fs/cgroup/user.slice/user-0.slice/session-c*.scope/marble-unit-proof.????????) ;;*)exit 46;;esac
[ "${1##*/}" = "${PWD##*/}" ] && [ -d "$1" ] ||exit 46
grep -Fxq '0::/' "$r/proc/1/cgroup"
mkdir -p "$r/sys/fs/cgroup"
mount --bind "$1" "$r/sys/fs/cgroup"
[ "$(stat -c %i:%d "$1")" = "$(stat -c %i:%d "$r/sys/fs/cgroup")" ] ||exit 47
echo "test_cgroup=private|scope=${1##*/}|root=own"
for n in null zero random urandom;do touch "$r/dev/$n";mount --bind "/dev/$n" "$r/dev/$n";done
mkdir "$r/run/package"
for p in analyze.rpm policy.rpm;do
 rpm2cpio "$p" > "$r/run/input"
 (cd "$r/run/package";"$bb" cpio -idu < ../input)
done
echo "97c2de76d80daa5678397a520d52d18ad38d74715f68a42a08045c0037102651  $r/run/package/usr/bin/systemd-analyze" |sha256sum -c -
chmod 0755 "$r/run/package" "$r/run/package/usr" "$r/run/package/usr/bin"
mount -t overlay -o "lowerdir=$r/run/package/usr/libexec:/usr/libexec,ro,nodev,nosuid" overlay "$r/usr/libexec"
cp /etc/sailfish-release "$r/etc/"
printf 'root:x:0:0::/:/bin/false\n' > "$r/etc/passwd"
printf 'root:x:0:\n' > "$r/etc/group"
echo '13885a42270ec55cadcf498573fe37c0' > "$r/etc/machine-id"
cp unit.sh "$r/test"
u=droid-hal-init.service
mkdir -p "$r/etc/systemd/system/$u.d" "$r/run/units/$u.d"
cp /usr/lib/systemd/system/"$u" "$r/run/units/"
for dir in 90 96 97 98;do cp units/"$dir"-*.conf "$r/run/units/$u.d/";done
for dir in 99 zz;do cp units/"$dir"-*.conf "$r/etc/systemd/system/$u.d/";done
cp "$r/run/package/usr/lib/systemd/system/$u.d/zzz-marble-hardware-policy.conf" "$r/run/policy.conf"
env -i LC_ALL=C HOME=/tmp PATH=/usr/sbin:/usr/bin:/sbin:/bin chroot "$r" /usr/sbin/capsh --drop=all --no-new-privs --shell=/bin/sh -- /test/unit.sh
