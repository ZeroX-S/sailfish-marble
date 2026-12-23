#!/bin/sh
# Handset: fixed partition digests only, no image transfer or writes.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] || exit 3
dev=/dev/disk/by-partlabel
src=$dev/boot_a
for name in boot_a boot_b vendor_boot_b dtbo_b;do
 path=$(readlink -f "$dev/$name")
 [ -b "$path" ]
 grep -Fxq "PARTNAME=$name" "/sys/class/block/${path##*/}/uevent"
 sys=$(readlink -f "/sys/class/block/${path##*/}")
 logical=$(cat "${sys%/*}/queue/logical_block_size")
 [ "$logical" = 4096 ]
 n=$(cat "$sys/size")
 case "$name:$n" in boot_a:393216|boot_b:393216|vendor_boot_b:196608|dtbo_b:49152) ;; *)exit 5;;esac
 echo "partition=$name|sectors512=$n|logical=$logical"
done
[ "$(readlink -f "$src")" = "$(readlink -f /dev/disk/by-partuuid/6fa8317d-3944-4487-9ecb-9840563bc2b8)" ]
[ "$(head -c 34607104 "$src" |sha256sum|cut -d' ' -f1)" = 93c11e06b0cfc355f733f3c58699d0b99add64d04faeb586ffb1d3ae0eabb1f7 ]
echo 'boot_a=known|prefix=34607104|pair=audio11-runtime'
sha256sum -c - <<'SUM'
2aa22fddfc58d5ca974ac859411dddc354dfb87dc6e97ea92e6e4e88d5d18aef  /dev/disk/by-partlabel/boot_b
874b4e8d5c73e1db1a5726422a9084d3ee2fb8f1fc1566982f5b40b02d767bc3  /dev/disk/by-partlabel/vendor_boot_b
0995433401e75743105d7c08000c709c44c3b4e6a6e2278ac211a8f0797a0d0b  /dev/disk/by-partlabel/dtbo_b
SUM
/usr/libexec/marble-official/ab/marble-ab-mark-successful --check
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
echo "slots=verified|write=0|changed_boot=0|b_partitions=3"
