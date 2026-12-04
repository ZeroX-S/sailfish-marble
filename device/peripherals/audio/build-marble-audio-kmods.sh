#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
kernel=$(realpath "${1:?LineageOS kernel checkout}")
kernel_output=$(realpath "${2:?paired kernel output}")
sources=$(realpath "${3:?LineageOS external module checkout}")
llvm=$(realpath "${4:?Android clang bin directory}")
output=$(realpath -m "${5:?new audio module output directory}")
jobs=${6:-2}
[[ "$jobs" =~ ^[1-9][0-9]*$ ]]
[[ $(git -c safe.directory="$kernel" -C "$kernel" rev-parse HEAD) == 992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0 ]]
[[ $(git -c safe.directory="$sources" -C "$sources" rev-parse HEAD) == eeab9528c72c99a6d54e8b5831f66f9f5bb329a7 ]]
test -s "$kernel_output/Module.symvers"
test -s "$kernel_output/arch/arm64/boot/Image"

mkdir "$output"
cp -a "$sources/qcom/opensource/audio-kernel" "$output/"
audio="$output/audio-kernel"
patch --batch --forward -d "$audio" -p1 < "$platform/audioreach-gpr-device-lifetime.patch"
patch --batch --forward -d "$audio" -p1 < "$platform/audio-pkt-probe-order.patch"
export PATH="$kernel_output/host-tools:$llvm:$PATH"
make -j"$jobs" -C "$kernel" O="$kernel_output" M="$audio" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    HOSTCC=gcc HOSTCXX=g++ CONFIG_LTO_CLANG_THIN= AUDIO_ROOT="$audio" MODNAME=audio_dlkm BOARD_PLATFORM=taro \
    CONFIG_SND_SOC_WAIPIO=m modules
test -s "$audio/Module.symvers"
test -s "$audio/asoc/machine_dlkm.ko"
test -s "$audio/asoc/codecs/aw882xx/aw882xx_dlkm.ko"
cat "$kernel_output/Module.symvers" "$audio/Module.symvers" > "$output/Module.symvers"
sha256sum "$output/Module.symvers" "$audio/asoc/machine_dlkm.ko" \
    "$audio/asoc/codecs/aw882xx/aw882xx_dlkm.ko"
