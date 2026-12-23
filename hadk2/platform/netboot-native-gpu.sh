#!/bin/sh
set -eu

prefix=/marble-gpu

device_node()
{
    identity=$1
    node=$2
    IFS=: read -r major minor < "$identity"
    [ -c "$node" ] || mknod -m 0660 "$node" c "$major" "$minor"
    [ "$(stat -Lc '%t:%T' "$node")" = "$(printf '%x:%x' "$major" "$minor")" ] ||
        blocked unexpected-device-node
    chown 0:100000 "$node"
    chmod 0660 "$node"
}

blocked()
{
    printf 'marble_vulkan=blocked|step=%s\n' "$1"
    exit 1
}

test -x "$prefix/bin/vulkan-submit-probe" || blocked missing-probe
test -s "$prefix/share/vulkan/icd.d/marble-freedreno.json" || blocked missing-turnip-icd
for _ in 1 2 3 4 5; do
    if [ -r /sys/class/kgsl/kgsl-3d0/dev ]; then break; fi
    sleep 1
done
if [ ! -r /sys/class/kgsl/kgsl-3d0/dev ]; then
    gpu=/sys/bus/platform/devices/3d00000.qcom,kgsl-3d0
    if [ -d "$gpu" ]; then
        driver=$(readlink "$gpu/driver" 2>/dev/null || printf 'unbound')
        printf 'marble_kgsl_platform=%s|driver=%s\n' "${gpu##*/}" "${driver##*/}"
    fi
    blocked missing-kgsl-device
fi
device_node /sys/class/kgsl/kgsl-3d0/dev /dev/kgsl-3d0
mkdir -p /dev/dma_heap
for identity in /sys/class/dma_heap/*/dev; do
    [ -r "$identity" ] || continue
    path=${identity%/dev}
    heap=${path##*/}
    device_node "$identity" "/dev/dma_heap/$heap"
    printf 'marble_dma_heap=%s|mode=ready\n' "$heap"
done

export LD_LIBRARY_PATH="$prefix/lib"
export VK_DRIVER_FILES="$prefix/share/vulkan/icd.d/marble-freedreno.json"
export VK_ICD_FILENAMES="$VK_DRIVER_FILES"
exec /usr/local/libexec/run-as-sailfish "$prefix/bin/vulkan-submit-probe"
