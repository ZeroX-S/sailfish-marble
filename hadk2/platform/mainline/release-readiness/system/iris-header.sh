#!/bin/sh
set -eu
src=/var/lib/marble-halium/partitions/vendor/firmware/vpu20_4v.mbn
echo "62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365  $src" |sha256sum -c -
echo size=$(stat -Lc %s "$src")
od -An -v -tx1 -N52 "$src"|tr -d ' \n'
echo
n=$(od -An -tu2 -j44 -N2 "$src"|tr -d ' ')
[ "$n" -gt 0 ] && [ "$n" -le 64 ] || exit 2
od -An -v -tx1 -j52 -N"$((32*n))" "$src" |tr -d ' \n'
echo
node=/sys/bus/platform/devices/aa00000.video-codec/of_node
tr '\0' '\n' <"$node/compatible"
if [ -e "$node/firmware-name" ];then tr '\0' '\n' <"$node/firmware-name";fi
h=$(od -An -tx1 -v "$node/memory-region"|tr -d ' \n')
for region in /proc/device-tree/reserved-memory/*;do
 [ -f "$region/phandle" ] && [ "$(od -An -tx1 -v "$region/phandle"|tr -d ' \n')" = "$h" ] || continue
 echo "region=${region##*/}"
 echo "reg=$(od -An -tx1 -v "$region/reg"|tr -d ' \n')"
done
