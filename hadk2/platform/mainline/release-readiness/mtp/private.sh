#!/bin/bash
# Execute only on the offline native builder. No external devices or user data.
set -euo pipefail
top=$(pwd -P)
base=${top%/*}
[[ "$base" =~ ^/var/tmp/marble-kabi\.[a-zA-Z0-9]+$ && "${top##*/}" =~ ^usb-release(-[a-zA-Z0-9]+)?$ ]]
rbase=$base/integration/revision2/lab8
[ "$(id -u)" = 0 ] && [ "$(uname -m)" = aarch64 ]
[[ "$(pwd -P)" = "$top" && -d "$rbase/usr/lib64" ]]
if [ "$#" = 0 ];then
 tmp=$(mktemp -d /var/tmp/marble-modes.XXXXXXXX)
 trap 'rm -rf -- "$tmp"' EXIT
 timeout -k 3 100 unshare --mount --ipc --net --pid --kill-child --fork bash "$0" "$tmp"
 exit
fi
[ "$$" = 1 ]
[[ "$1" = /var/tmp/marble-modes.* ]]
mount --make-rprivate /
t=$1
mkdir "$t"/{upper,work,root}
r=$t/root
mount -t overlay overlay -o "lowerdir=$rbase,upperdir=$t/upper,workdir=$t/work" "$r"
for sub in dev tmp run sys home config;do mkdir -p "$r/$sub";mount -t tmpfs -o size=20m tmpfs "$r/$sub";done
mkdir -p "$r"/{proc,dev/shm,run/dbus,run/systemd/boot-status,run/bin,sys/class,sys/bus,etc/modprobe.d}
for f in null zero urandom random;do touch "$r/dev/$f";mount --bind "/dev/$f" "$r/dev/$f";done
mount -t proc proc -o nosuid,nodev,noexec "$r/proc"
cp build-2/rpm-final/*.rpm "$r/run/candidate.rpm"
cp test-modes.sh "$r/run/test.sh"
for tree in candidate baseline;do
 install -m755 "build-2/$tree/usb_moded" "$r/run/bin/$tree"
done
env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C chroot "$r" /bin/sh /run/test.sh
