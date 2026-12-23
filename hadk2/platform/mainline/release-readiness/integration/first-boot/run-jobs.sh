#!/bin/sh
# Sourced after assembling and validating the complete trial overlay.
# Create a fresh, separate nested RAM upper layer for each job sequence.
set -eu
[ "$$" = 1 ] && [ "$mode" = combined ] && [ "$base" = "$PWD" ]
[ "$(findmnt -nro FSTYPE --mountpoint "$vroot")" = overlay ]
[ "$(awk 'NR>2 {print $1}' /proc/net/dev)" = lo: ] && [ "$(hostname)" = marble-build ]
[ "$(readlink /proc/self/ns/pid)" = "$(readlink /proc/1/ns/pid)" ]
[ -z "$(pidof ssud ||:)" ] && [ -z "$(pidof pulseaudio ||:)" ] && [ -z "$(pidof lipstick ||:)" ]
for action in original candidate;do
  cooldown "$action"
  top=$w/test-$action
  if [ "$action" = original ];then
    root=$top/fresh
    mkdir -m700 "$top" "$root" "$top/upper" "$top/work"
    mount -t overlay -o "nosuid,nodev,lowerdir=$vroot,upperdir=$top/upper,workdir=$top/work" overlay "$root"
  else
    mkdir -m700 "$top"
    c=$top/check
mkdir -p "$c/bin" "$c/ns" "$c/run" "$c/proc/device-tree/chosen" "$c/sysroot"
cp "$bb" "$c/bin/busybox";chmod 700 "$c/bin/busybox"
cp guard publish storage-init early publish-test.sh "$c/"
cp cmdline "$c/proc/cmdline"
cp bootargs "$c/proc/device-tree/chosen/bootargs"
mount -t proc -o ro,subset=pid,nosuid,nodev,noexec proc "$c/ns"
ln -s /ns/self/mounts "$c/proc/mounts"
ln -s /ns/self "$c/proc/self"
mount -t tmpfs -o mode=0755,size=16m,nosuid,nodev tmpfs "$c/run"
mkdir -m700 "$c/run/marble-trial" "$c/run/marble-trial/source"
src=$c/run/marble-trial/source
mount -t tmpfs -o mode=0700,size=4m,nosuid,nodev tmpfs "$src"
mkdir -m755 "$src/marble-trial9"
mount --bind "$vroot" "$src/marble-trial9"
mount -o remount,bind,ro,nodev,nosuid,noexec "$src/marble-trial9"
mount -o remount,ro,nodev,nosuid,noexec "$src"
env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C chroot "$c" /bin/busybox sh /publish-test.sh
    root=$c/sysroot
  fi
  [ "$(findmnt -nro FSTYPE --mountpoint "$root")" = overlay ]
  devices "$root"
  mkdir -m700 "$root/run/test"
  cp -R tests/. "$root/run/test/"
  cp /proc/sys/kernel/random/uuid "$top/id"
  tr -d '-' < "$top/id" > "$root/run/machine"
  [ ! -s "$root/etc/machine-id" ] && [ ! -L "$root/etc/machine-id" ]
  mount --bind "$root/run/machine" "$root/etc/machine-id"
  mount -o remount,bind,ro,nosuid,nodev,noexec "$root/etc/machine-id"
  # Host D-Bus, /dev and /sys remain outside. Fake hardware is not used.
  "$bb" timeout -k 3 124 /usr/bin/unshare --mount --pid --fork --kill-child --net --ipc --propagation private sh ./inside.sh "$root" "$action"
  echo "nested_ended=$action|status=0"
  sleep 1
  umount "$root/etc/machine-id"
  for part in run dev sys proc;do umount -R "$root/$part";done
  umount "$root"
  if [ "$action" = candidate ];then
     umount "$c/run"
     umount "$c/ns"
     (cd "$vroot"; "$bb" sha256sum -s -c "$base/after.sha256")
     echo 'published_overlay=withdrawn|lower_files=86'
  fi
  [ ! -s "$vroot/etc/machine-id" ] && [ ! -e "$vroot/home/defaultuser" ]
  [ ! -e "$vroot/media/sdcard" ] && [ ! -L "$vroot/media/sdcard" ]
  [ "$(getcap "$vroot/usr/bin/timed")" = "" ]
  count=$(find "$vroot/etc/oneshot.d/0" -type l|wc -l)
  [ "$count" = 9 ] ||exit 90
  echo "undo=$action|jobs=$count|user_absent=1|media_absent=1|timed_cap=empty|identity=empty"
done
