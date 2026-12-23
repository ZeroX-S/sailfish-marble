#!/bin/sh
set -eu
[ "$$" = 1 ] && [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
case "$1" in /run/mbl-image9.????????/isolated/test-original/fresh|/run/mbl-image9.????????/isolated/test-candidate/check/sysroot) ;;*)exit 75;;esac
[ "$(readlink /proc/1/ns/pid)" != "$(readlink /proc/self/ns/pid)" ]
[ "$(findmnt -nro FSTYPE --mountpoint "$1")" = overlay ]
mount --make-rprivate /
mount -t proc -o nosuid,nodev,noexec,ro proc /proc
mount -t proc -o nosuid,nodev,noexec,ro,subset=pid proc "$1/proc"
[ "$(readlink /proc/1/ns/pid)" = "$(readlink /proc/self/ns/pid)" ] && [ ! -e "$1/proc/sys" ]
echo "nested=$2|pid=$$|net=lo|cpu=$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)"
limited "$1" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C HOME=/root TZ=UTC /bin/sh /run/test/test-jobs.sh "$2"
for item in /proc/[0-9]*/comm;do
 if [ -r "$item" ];then
  case "$(cat "$item" || :)" in sh|cat|awk|'') ;; *)echo "nested_exit_child=$(cat "$item" || :)";;esac
 fi
done
