#!/bin/sh
# Only the fixed hardware service configurations and major/minor numbers.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
sha256sum -c - <<'PINS'
90b93493f03c9456ae2cf889304f5466fd599e1ef849d90d65dfa1545f258e25  /usr/share/marble-halium/android.conf
314e6bcf61478884d1c44b986c2a34cb44cb618abb506b1e5cc0b5f241671982  /run/marble-halium/android.conf
ef67b8beaadcbd81580803df8aedb425d2b9529bacf7bb3734f279dd86dfee42  /run/marble-halium-sensors/sscrpcd.rc
PINS
awk '/^lxc.mount.entry = tmpfs dev\/dri /{seen=1}seen {print}' /usr/share/marble-halium/android.conf |tail -32
tail -13 /run/marble-halium/android.conf
for f in /sys/class/drm/card*/dev /sys/class/dma_heap/system/dev /sys/class/kgsl/kgsl-3d0/dev;do
 [ -r "$f" ] && echo "$f=$(cat "$f")"
done
for n in fastrpc-sdsp binder hwbinder vndbinder; do stat -Lc "node=$n|id=%t:%T" "/dev/$n";done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
