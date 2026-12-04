#!/usr/bin/env bash
set -euo pipefail

kernel=$(realpath "${1:?LineageOS kernel checkout}")
kernel_output=$(realpath "${2:?paired kernel output}")
sources=$(realpath "${3:?LineageOS external module checkout}")
llvm=$(realpath "${4:?Android clang bin directory}")
output=$(realpath -m "${5:?new display module output directory}")
jobs=${6:-2}
[[ "$jobs" =~ ^[1-9][0-9]*$ ]]
[[ $(git -C "$kernel" rev-parse HEAD) == 992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0 ]]
[[ $(git -C "$sources" rev-parse HEAD) == eeab9528c72c99a6d54e8b5831f66f9f5bb329a7 ]]
test -s "$kernel_output/Module.symvers"
test -s "$kernel_output/arch/arm64/boot/Image"
mkdir -p "$output"
if [[ ! -d "$output/qcom" ]]; then cp -a "$sources/qcom" "$output/"; fi
export PATH="$llvm:$kernel_output/host-tools:$PATH"

kbuild=(make -C "$kernel" O="$kernel_output" ARCH=arm64 LLVM=1 LLVM_IAS=1
        HOSTCC=gcc HOSTCXX=g++ TARGET_PRODUCT=marble KERNEL_SRC="$kernel"
        OUT_DIR="$kernel_output" -j"$jobs")
mmrm="$output/qcom/opensource/mmrm-driver"
display="$output/qcom/opensource/display-drivers"
"${kbuild[@]}" M="$mmrm" MMRM_ROOT="$mmrm" modules
"${kbuild[@]}" M="$display/msm" DISPLAY_ROOT="$display/" \
    KBUILD_EXTRA_SYMBOLS="$mmrm/Module.symvers" modules

test -s "$mmrm/Module.symvers"
test -s "$display/msm/msm_drm.ko"
cat "$kernel_output/Module.symvers" "$mmrm/Module.symvers" > "$output/Module.symvers"
sha256sum "$output/Module.symvers" "$display/msm/msm_drm.ko"
