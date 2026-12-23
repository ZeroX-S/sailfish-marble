#!/system/bin/sh
set -eu

base=$1
root=$base/root
if [ "$#" -gt 1 ]; then
    group=$2
    case "$group" in
        /sys/fs/cgroup/marble-sailfish-[a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9]) ;;
        *) exit 2 ;;
    esac
    printf '%s\n' "$$" > "$group/cgroup.procs"
fi
"$base/mount-helper" private
mount -t proc -o ro,nosuid,nodev,noexec proc "$root/proc"
mount -t tmpfs -o mode=0755,size=64m tmpfs "$root/run"
mount -t tmpfs -o mode=0755,size=8m tmpfs "$root/dev"
mknod -m 666 "$root/dev/null" c 1 3
mknod -m 666 "$root/dev/zero" c 1 5
mknod -m 666 "$root/dev/random" c 1 8
mknod -m 666 "$root/dev/urandom" c 1 9
mknod -m 666 "$root/dev/tty" c 5 0
mkdir -p "$root/dev/shm"
chmod 1777 "$root/dev/shm"
exec chroot "$root" /usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin \
    /bin/sh /usr/local/libexec/marble-sailfish-session
