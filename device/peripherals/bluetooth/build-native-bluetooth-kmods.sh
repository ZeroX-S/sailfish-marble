#!/usr/bin/env bash
set -euo pipefail

kernel=$(realpath "${1:?LineageOS kernel checkout required}")
kernel_output=$(realpath "${2:?paired kernel output required}")
llvm=$(realpath "${3:?Android clang bin directory required}")
output=$(realpath -m "${4:?new module output directory required}")
test -s "$kernel_output/Module.symvers"
test -s "$kernel_output/arch/arm64/boot/Image"
test "$(git -c safe.directory="$kernel" -C "$kernel" rev-parse HEAD)" = 992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0

build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
mkdir "$build/drivers" "$build/bnep"
cp "$kernel/drivers/bluetooth/"{btpower.c,btfm_slim.h,hci_vhci.c} "$build/drivers/"
printf '%s\n' 'obj-m += btpower.o hci_vhci.o' > "$build/drivers/Makefile"
cp "$kernel/net/bluetooth/bnep/"{Makefile,bnep.h,core.c,sock.c,netdev.c} "$build/bnep/"

export PATH="$kernel_output/host-tools:$llvm:$PATH"
make -j2 -C "$kernel" O="$kernel_output" M="$build/drivers" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    HOSTCC=gcc HOSTCXX=g++ CONFIG_LTO_CLANG_THIN= modules
make -j2 -C "$kernel" O="$kernel_output" M="$build/bnep" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    HOSTCC=gcc HOSTCXX=g++ CONFIG_LTO_CLANG_THIN= CONFIG_BT_BNEP=m \
    KCFLAGS='-DCONFIG_BT_BNEP_MC_FILTER=1 -DCONFIG_BT_BNEP_PROTO_FILTER=1' modules

mkdir "$output"
install -m 0644 "$build/drivers/"{btpower,hci_vhci}.ko "$build/bnep/bnep.ko" "$output/"
(cd "$output" && sha256sum ./*.ko > SHA256SUMS)
