#!/bin/sh
# Run in marble-android-builder; only M= and scratch live in the Wave 3B directory.
set -eux
w=/work/build-modem-gnss
s=/work/android-source/kernel/xiaomi/sm8450
m=$s-modules/qcom/opensource
o=/work/marble-core-pidns
test "$(cat "$o/include/config/kernel.release")" = 5.10.245-gki-g992742f9cdcc
mkdir -p "$w/kmods" "$w/tmp"
cd "$w/kmods"
mkdir -p dataipa core ext
cp -R "$m/dataipa/drivers/platform/msm/." dataipa/
cp -R "$m/datarmnet/core/." core/
cp -R "$m/datarmnet-ext/." ext/
cp "$s"/drivers/soc/qcom/memshare/*.[ch] "$s"/drivers/uio/msm_sharedmem/*.[ch] .
cp "$s"/drivers/platform/msm/ipa_fmwk/ipa_fmwk.c "$s"/drivers/soc/qcom/glink_pkt.c .
cat > Kbuild <<'KBUILD'
obj-m += heap_mem_ext_v01.o msm_memshare.o msm_sharedmem.o ipa_fmwk.o glink_pkt.o
obj-m += dataipa/ core/ ext/offload/ ext/perf_tether/ ext/perf/ ext/shs/ ext/wlan/ ext/aps/ ext/sch/
KBUILD
export TMPDIR=$w/tmp
export PATH="$o/host-tools:/work/android-source/prebuilts/clang/host/linux-x86/clang-r536225/bin:$PATH"
make -j3 -C "$s" O="$o" M="$PWD" ARCH=arm64 LLVM=1 LLVM_IAS=1 HOSTCC=gcc HOSTCXX=g++ \
    OBJDUMP="$w/llvm-objdump-kbuild" CONFIG_LTO_CLANG_THIN= RMNET_CORE_INC_DIR="$PWD/core" modules
