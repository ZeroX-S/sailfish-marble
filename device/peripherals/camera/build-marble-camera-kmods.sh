#!/usr/bin/env bash
set -euo pipefail

kernel=$(realpath "${1:?LineageOS kernel checkout required}")
kernel_output=$(realpath "${2:?paired kernel output required}")
modules=$(realpath "${3:?LineageOS external module checkout required}")
llvm=$(realpath "${4:?Android clang bin directory required}")
mmrm=$(realpath "${5:?paired MMRM Module.symvers required}")
output=$(realpath -m "${6:?new camera output directory required}")
test "$(git -c safe.directory="$kernel" -C "$kernel" rev-parse HEAD)" = 992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0
test "$(git -c safe.directory="$modules" -C "$modules" rev-parse HEAD)" = eeab9528c72c99a6d54e8b5831f66f9f5bb329a7
test -s "$kernel_output/Module.symvers"
test -s "$mmrm"

build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
cp -a "$modules/qcom/opensource/camera-kernel/." "$build/"
export PATH="$kernel_output/host-tools:$llvm:$PATH"
make -j4 -C "$kernel" O="$kernel_output" M="$build" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    HOSTCC=gcc HOSTCXX=g++ CAMERA_KERNEL_ROOT="$build" KERNEL_ROOT="$kernel" MODNAME=camera \
    TARGET_PRODUCT=lineage_marble KBUILD_EXTRA_SYMBOLS="$mmrm" modules
mkdir "$output"
install -m 0644 "$build/camera.ko" "$output/"
(cd "$output" && sha256sum camera.ko > SHA256SUMS)
