#!/bin/sh
# QEMU only. The disk arguments are read-only copies of the signed OTA partitions.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
export MARBLE_HAL_ROOT=/mnt/slot
p=/usr/libexec/marble-camera-suspend-v1/camera
b=/opt/camera-viewfinder-v1/camera
d=/run/slot-test
a=$d/android
fds=$d/binderfs
nodes=$d/nodes
mkdir -p "$MARBLE_HAL_ROOT/system" "$MARBLE_HAL_ROOT/system_ext" "$MARBLE_HAL_ROOT/vendor"
mount -t ext4 -o ro,noload /dev/sdb "$MARBLE_HAL_ROOT/system"
mount -t ext4 -o ro,noload /dev/sdc "$MARBLE_HAL_ROOT/system_ext"
mount -t ext4 -o ro,noload /dev/sdd "$MARBLE_HAL_ROOT/vendor"
(cd "$MARBLE_HAL_ROOT/vendor" && sha256sum -c "$b/vendor.sha256" >/dev/null)
mkdir -p "$a/system" "$a/system_ext" "$a/vendor" "$a/dev/socket" "$a/dev/dma_heap" "$a/proc" "$a/sys" "$fds" "$nodes"
for n in null random urandom binder vndbinder hwbinder; do : > "$a/dev/$n"; done
"$p/bin/camera-property-service" --seed "$a/dev/__properties__"
"$p/bin/camera-property-service" "$a/dev/__properties__" "$a/dev/socket/property_service" > "$d/props" 2>&1 &
props=$!
"$p/receive-android-logdw" "$a/dev/socket/logdw" > "$d/android.log" 2>&1 &
logger=$!
mount -t binder binder "$fds"
"$p/bin/create-hwbinder" "$fds/binder-control"
loader=$p/lib/ld-linux-aarch64.so.1
"$loader" --library-path "$p/lib" "$p/bin/probe-camera-hidl-services" "$fds/marble-hwbinder" > "$d/hidl" 2>&1 &
hidl=$!
"$loader" --library-path "$p/lib" "$p/bin/marble-camera-aidl-registry" "$fds/binder" > "$d/binder" 2>&1 &
binder=$!
"$loader" --library-path "$p/lib" "$p/bin/marble-camera-aidl-registry" "$fds/vndbinder" > "$d/vnd" 2>&1 &
vnd=$!
sleep 1
if [ -d /sys/firmware/devicetree/base/camera-test-heap ]; then
    mods=/lib/modules/$(uname -r)
    dep=$(sed -n 's/^qcom_dma_heaps.ko: //p' "$mods/modules.dep")
    set -- qcom_dma_heaps.ko
    for f in $dep; do set -- "$f" "$@"; done
    for f do
        name=$(echo "${f%.ko}" | tr - _)
        [ -d "/sys/module/$name" ] || insmod "$mods/$f"
    done
    mkdir -p /dev/dma_heap
    for n in /sys/class/dma_heap/*; do
        [ -r "$n/dev" ] || continue
        IFS=: read -r major minor < "$n/dev"
        [ -c "/dev/dma_heap/${n##*/}" ] || mknod "/dev/dma_heap/${n##*/}" c "$major" "$minor"
    done
fi
ls -l /dev/dma_heap 2>/dev/null || echo qemu_dma_heaps=absent
unshare -m /bin/sh "$b/probe-camera-frames.sh" --allocator "$a" "$nodes" "$fds" > "$d/allocator" 2>&1 &
allocator=$!
trap 'kill "$allocator" "$hidl" "$binder" "$vnd" "$logger" "$props" 2>/dev/null || :' 0
for tick in 1 2 3 4 5 6; do
    grep -Fq '::IAllocator/default' "$d/hidl" && break
    sleep 1
done
tail -10 "$d/allocator"
cat "$d/hidl" | tail -18
cp /slot-allocator "$a/camera-frame-probe"
. "$p/run-timeout.sh"
rc=0
run_timeout 12 unshare -m /bin/sh "$b/probe-camera-frames.sh" --capture "$a" "$nodes" "$fds" 0 configure || rc=$?
printf 'qemu_slot_alloc_exit=%s\n' "$rc"
cat "$d/binder" "$d/vnd" | tail -18
tail -35 "$d/android.log"
