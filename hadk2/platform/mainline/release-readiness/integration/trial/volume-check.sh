#!/bin/sh
set -eu
bb(){ /usr/libexec/marble-official/busybox "$@"; }
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
sha256sum /usr/libexec/marble-official/busybox
for name in root home;do
  name=sailfish-$name
  echo "name=$name|path=$(bb readlink -f "/dev/mapper/$name")|rdev=$(bb stat -Lc %t:%T "/dev/mapper/$name")"
done
trial_geometry
trial_volumes
echo 'geometry=verified|mappings=2|opened=0|mounts=0'
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
