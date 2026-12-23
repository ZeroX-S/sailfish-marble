#!/bin/bash
# From macOS. Collect the offline AArch64 build files and run two diskless guests.
set -euo pipefail
base=$(cat "$K/builder")
d=$base/power-abi
tools=$R/kernel/rebuild
limactl shell marble-hadk -- bash -c "cd $d;grep -Fxq power_build_result=0 build.log && grep -q '^power_abi=pass' build.log"
limactl shell marble-hadk -- tar -C "$d" -cf - build.log config-merge.log power.diff board-check.log board-crcs.log board-coverage.log depmod-crc.log depmod-system.log mce-guest|tar -C "$Z" -xf -
limactl shell marble-hadk -- tar -C "$d" -cf - release-tree > "$Z/release-tree.tar"
cp "$K/early.json" "$Z/"
python3 -B "$tools/read-transfer.py" "$Z" |tee "$Z/transfer-verification.log"
python3 -B "$tools/early-modules.py" "$FIT" --kernel-release 7.2.8-marble-hadk2 --release "$Z/release-tree" --adc "$W/hadk-after11-20261218/adc/offline-only.dtb" > "$Z/early-rebuilt.json"
python3 -B "$P/../halium/validate-kernel-config.py" --cgroup-v2 "$Z/release-tree/metadata/Image" > "$Z/image-compat.log"
for id in control power;do
 if [ "$id" = control ];then tree=$K/release-tree; r=7.2.8-marble-hadk1;else tree=$Z/release-tree;r=7.2.8-marble-hadk2;fi
 python3 -B "$tools/qemu-smoke.py" "$FIT" "$tree/metadata/Image" "$tree/lib/modules/$r" "$K/old-evdev.ko" "$Z/guest-$id.log" --kernel-release "$r" --full --mce-test "$Z/mce-guest" > "$Z/guest-$id.json" || { tail -12 "$Z/guest-$id.log";exit 1; }
 tail -6 "$Z/guest-$id.log"
done
cat "$Z/board-crcs.log" "$Z/board-coverage.log"
