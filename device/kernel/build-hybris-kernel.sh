#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
source_tree=$(realpath "$1")
llvm_bin=$(realpath "$2")
output=$(realpath -m "$3")
jobs=${4:-4}
mode=${5:-full}
scope=${6:-image}
[[ "$jobs" =~ ^[1-9][0-9]*$ ]]
[[ "$mode" == full || "$mode" == qemu-smoke || "$mode" == thin-lto ]]
[[ "$scope" == image || "$scope" == core-modules ]]
mkdir -p "$output"
export PATH="$llvm_bin:$PATH"
if ! command -v python >/dev/null; then
    mkdir -p "$output/host-tools"
    ln -sfn "$(command -v python3)" "$output/host-tools/python"
    export PATH="$output/host-tools:$PATH"
fi

revision=$(git -C "$source_tree" rev-parse HEAD)
[[ "$revision" == 992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0 ]]
"$llvm_bin/clang" --version
"$llvm_bin/ld.lld" --version
cd "$source_tree"
configs=arch/arm64/configs
fragment="$platform/kernel-early-boot.fragment"
ARCH=arm64 scripts/kconfig/merge_config.sh -m -O "$output" \
    "$configs/gki_defconfig" "$configs/vendor/waipio_GKI.config" \
    "$configs/vendor/xiaomi_GKI.config" "$configs/vendor/marble_GKI.config" \
    "$configs/vendor/debugfs.config" "$fragment"
if [[ "$mode" == qemu-smoke ]]; then
    scripts/config --file "$output/.config" --disable LTO_CLANG_THIN --disable LTO_CLANG_FULL \
        --enable LTO_NONE --disable CFI_CLANG --disable DEBUG_INFO
elif [[ "$mode" == thin-lto ]]; then
    scripts/config --file "$output/.config" --disable LTO_CLANG_FULL \
        --enable LTO_CLANG_THIN --disable DEBUG_INFO
fi
kernel_make=(make ARCH=arm64 LLVM=1 LLVM_IAS=1 HOSTCC=gcc HOSTCXX=g++ O="$output")
if [[ "$scope" == core-modules ]]; then
    kernel_make+=(TARGET_PRODUCT=marble)
fi
"${kernel_make[@]}" olddefconfig

while IFS= read -r option; do
    [[ "$option" == CONFIG_*=* ]] || continue
    grep -Fx "$option" "$output/.config"
done < "$fragment"
if [[ "$mode" == qemu-smoke ]]; then
    grep -Fx 'CONFIG_LTO_NONE=y' "$output/.config"
elif [[ "$mode" == thin-lto ]]; then
    grep -Fx 'CONFIG_LTO_CLANG_THIN=y' "$output/.config"
    grep -Fx 'CONFIG_CFI_CLANG=y' "$output/.config"
fi

targets=(Image)
if [[ "$scope" == core-modules ]]; then
    targets+=(modules)
fi
"${kernel_make[@]}" -j"$jobs" "${targets[@]}"
file "$output/arch/arm64/boot/Image"
if [[ "$scope" == core-modules ]]; then
    test -s "$output/Module.symvers"
    sha256sum "$output/arch/arm64/boot/Image" "$output/.config" "$output/Module.symvers"
    printf 'marble_kernel_core=ready|release=%s\n' "$(cat "$output/include/config/kernel.release")"
else
    sha256sum "$output/arch/arm64/boot/Image" "$output/.config"
fi
