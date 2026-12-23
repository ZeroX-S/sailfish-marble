#!/bin/sh
set -eu
umask 077
case "$PWD" in /run/mbl-window.????????) ;; *)exit 15;;esac
[ "$$" = 1 ] && [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
mount --make-rprivate /
r=$PWD/view
mount -t tmpfs -o size=8m,mode=0700,nosuid tmpfs "$r"
mkdir -p "$r/bin" "$r/dev" "$r/proc/sys/kernel/random"
cp busybox "$r/bin/busybox"
cp reader "$r/bin/marble-window"
cp hooks charge unit init.preview lab.sh "$r/"
chmod 700 "$r/bin/busybox" "$r/bin/marble-window"
f=/proc/sys/kernel/random/boot_id
touch "$r$f"
mount --bind "$f" "$r$f"
mount -o remount,bind,ro,nodev,nosuid,noexec "$r$f"
echo 'private=cpu0|nice=19|tmpfs_mib=8|net=lo|systemd=absent|root_data=absent'
for test in unavailable user charge conflict link stale archive;do
    if [ "$test" = user ];then
        [ "$(stat -c %t:%T /dev/kmsg)" = 1:b ] && [ ! -L /dev/kmsg ]
        touch "$r/dev/kmsg"
        mount --bind /dev/kmsg "$r/dev/kmsg"
        mount -o remount,bind,ro,nosuid,noexec "$r/dev/kmsg"
        [ "$(stat -c %t:%T "$r/dev/kmsg")" = 1:b ]
        opts=$(findmnt -no OPTIONS --mountpoint "$r/dev/kmsg")
        case ",$opts," in *,ro,*) ;; *)exit 21;;esac
        echo 'input=kmsg|access=read-only'
    fi
    mkdir "$r/run"
    env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C chroot "$r" /bin/busybox sh /lab.sh "$test"
    rm -rf "$r/run"
    [ ! -e "$r/run" ]
    sleep .2
done
umount "$r/dev/kmsg"
umount "$r$f"
umount "$r"
echo 'unmounted=3|live_units=0'
