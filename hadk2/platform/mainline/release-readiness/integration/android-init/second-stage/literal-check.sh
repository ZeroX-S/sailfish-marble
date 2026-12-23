#!/bin/sh
# Calculate the expected hash on an output stream only.
set -eu
export LC_ALL=C
[ "$(lxc-info -n android -pH)" = 1445 ] && [ "$(awk '{print $22}' /proc/1445/stat)" = 1426 ]
bb=/usr/libexec/marble-official/busybox
f=/run/marble-halium/root/vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so
echo "796250c1cec7a339f38918dccc36b7e7c6dec0f7e7164dc5f26ac5d823fe8d08  $f"|sha256sum -c -
old=/sys/class/power_supply/battery/capacity
path=/dev/marble-health-qcom-battmgr-capacity
[ "$(dd if="$f" bs=1 skip=26595 count=40 2>/dev/null)" = "$old" ]
[ "${#path}" = 40 ]
[ ! -e "/proc/1445/root$path" ] && [ ! -e "$path" ]
before(){ "$bb" head -c 26595 "$f"; }
after(){ "$bb" tail -c +26636 "$f"; }
{ before;printf %s "$old";after; }|sha256sum
{ before;printf %s "$path";after; }|sha256sum
echo "bytes=$(stat -c %s "$f")|start=26595|end=26635|realpath=$(readlink -f /sys/class/power_supply/qcom-battmgr-bat/capacity)"
grep -E '^(tmpfs )?/run ' /proc/mounts |cut -c1-115
sha256sum "$f"
