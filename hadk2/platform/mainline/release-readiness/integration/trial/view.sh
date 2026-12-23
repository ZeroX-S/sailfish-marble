#!/bin/sh
# A synthetic mount tree only. No block devices, live root, home or system bus.
set -eu
umask 077
case "$PWD" in /run/mbl-pair9.????????) ;; *)exit 15;;esac
[ "$$" = 1 ] && [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
mount --make-rprivate /
r=$PWD/view
mount -t tmpfs -o size=16m,mode=0700,nosuid,nodev tmpfs "$r"
mkdir -p "$r/bin" "$r/proc/device-tree/chosen" "$r/run/marble-trial/source" "$r/ns" "$r/sysroot" "$r/back"
cp busybox "$r/bin/busybox"
chmod 700 "$r/bin/busybox"
cp guard init.preview lab.sh samples/* "$r/"
cp cmdline "$r/proc/cmdline"
cp bootargs "$r/proc/device-tree/chosen/bootargs"
tar -xf controls.tar -C "$r/back"
[ -z "$(find "$r" \( -type b -o -type c \) -print)" ]
mount -t proc -o ro,hidepid=2,subset=pid,nosuid,nodev,noexec proc "$r/ns"
ln -s /ns/self/mounts "$r/proc/mounts"
echo "scope=ram|cpu=0|nice=19|net=lo|tmpfs=16|devices=0|live_mounts=0|systemd=absent"
for i in preflight first second;do
    if [ "$i" != preflight ];then
        dest=$r/run/marble-trial/source
        mount --bind "$r/back" "$dest"
        mount -o remount,bind,ro,nodev,nosuid,noexec "$dest"
    fi
    env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C chroot "$r" /bin/busybox sh /lab.sh "$i"
    if [ "$i" != preflight ];then
        [ "$(findmnt -nr -o FSTYPE --mountpoint "$r/sysroot")" = overlay ]
        [ ! -e "$r/run/marble-trial/source/marble-trial9" ] && [ ! -e "$r/run/marble-trial/memory/upper" ]
        umount "$r/sysroot"
        rmdir "$r/run/marble-trial/memory"
        [ -z "$(ls -A "$r/sysroot")" ]
        echo "discard=$i|lower_detached=1|upper_detached=1|overlay_gone=1"
    fi
    sleep .25
done
umount "$r/ns"
umount "$r"
echo "tmpfs_gone=1|service_start=0|init_called=0"
