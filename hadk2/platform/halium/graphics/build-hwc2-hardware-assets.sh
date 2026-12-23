#!/bin/bash
# Collect the verified device-local assets from the physical Halium trial.
set -euo pipefail
export LC_ALL=C

if [[ $# -lt 3 || $# -gt 4 || $(uname -s) != Linux ]]; then
    printf 'Usage (Linux): %s KGSL_DIRECTORY DISPLAY_DIRECTORY NEW_OUTPUT_DIRECTORY [KERNEL_BUILD]\n' "$0" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
kgsl=$(realpath -e -- "$1")
display=$(realpath -e -- "$2")
parent=$(cd -- "$(dirname -- "$3")" && pwd -P)
output=$parent/$(basename -- "$3")
[[ ! -e $output && ! -L $output ]]
kernel=
if [[ $# == 4 ]]; then
    kernel=$(realpath -e -- "$4")
    (cd "$kernel"; sha256sum -c --quiet --strict SHA256SUMS)
    grep -Eq '^build_mode=halium-sde-kgsl(-bt-camera(-tipc)?)?-build$' "$kernel/SOURCE"
    mainline=$(cd -- "$source/../../mainline" && pwd -P)
    patch_sha=$(sha256sum "$mainline/dpu-sde-7.2.8/SHA256SUMS" | awk '{print $1}')
    grep -Fxq "dpu_sde_patch_manifest_sha256=$patch_sha" "$kernel/SOURCE"
    release=$(cat "$kernel/kernel.release")
    [[ $release == 7.2.8 ]]
fi
stage=$(mktemp -d -- "$parent/.marble-hwc2-assets.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT

while read -r expected file; do
    case "$kernel:$file" in
        ?*:gpu/msm_kgsl.ko)
            install -D -m 0644 "$kernel/kgsl/msm_kgsl.ko" "$stage/$file"
            ;;
        ?*:evdev.ko)
            zstd -dc -- "$kernel/lib/modules/$release/kernel/drivers/input/evdev.ko.zst" > "$stage/$file"
            ;;
        *)
            case "$file" in
                gpu/*) input="$kgsl/${file#gpu/}" ;;
                *) input="$display/$file" ;;
            esac
            install -D -m 0644 "$input" "$stage/$file"
            (cd "$stage"; printf '%s  %s\n' "$expected" "$file" | sha256sum -c -)
            ;;
    esac
done < "$source/hwc2-hardware.sha256"
if [[ -n $kernel ]]; then
    for module in gpu/msm_kgsl.ko evdev.ko; do
        vermagic=$(modinfo -F vermagic "$stage/$module")
        [[ $vermagic == "$release "* && $vermagic == *' aarch64' ]]
    done
    {
        while read -r _ file; do
            (cd "$stage"; sha256sum -- "$file")
        done < "$source/hwc2-hardware.sha256"
    } > "$stage/hwc2-hardware.sha256"
fi
mv -T -- "$stage" "$output"
