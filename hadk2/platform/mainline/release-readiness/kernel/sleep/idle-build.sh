#!/bin/bash
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export PATH=/usr/lib/llvm-19/bin:$PATH LC_ALL=C LOCALVERSION=-marble-hadk2 KBUILD_BUILD_VERSION=8-postmarketOS
export KBUILD_BUILD_USER=marble KBUILD_BUILD_HOST=marble-hadk KBUILD_BUILD_TIMESTAMP='Mon Dec  1 00:00:00 UTC 2026'
src=$PWD/linux
obj=$PWD/power-abi/obj
echo '727ab055fc12f3668b6991fe065376f4539ed6c4768a9a04505c290b1b46db19  power-abi/obj/Module.symvers'|sha256sum -c -
cd sleep-virt
echo 'obj-m := virt_wfi.o' >Makefile
make -C "$src" O="$obj" M="$PWD" ARCH=arm64 LLVM=1 -j1 modules
llvm-strip -g -o wfi.ko virt_wfi.ko
modinfo -F vermagic wfi.ko
sha256sum wfi.ko
