#!/bin/sh
# Build kernel-tree drivers as external modules, preserving the paired kernel output.
set -eux
work=/work/build-peripherals-p1p2
android=/work/android-source
src=$android/kernel/xiaomi/sm8450
out=/work/marble-core-pidns
test "$(cat "$out/include/config/kernel.release")" = 5.10.245-gki-g992742f9cdcc
cd "$work"
mkdir -p companions home tmp
export HOME=$work/home TMPDIR=$work/tmp
cd companions
cp "$src"/drivers/bluetooth/btpower.c "$src"/drivers/bluetooth/btfm_slim.h "$src"/drivers/bluetooth/hci_vhci.c .
cp "$src"/drivers/bluetooth/btfm_slim*.c "$src"/drivers/bluetooth/btfm_slim_slave.h .
mkdir -p slimbus dma/qcom
cp "$src"/drivers/slimbus/*.c "$src"/drivers/slimbus/*.h "$src"/drivers/slimbus/Makefile slimbus/
echo 'CFLAGS_qcom-ngd-ctrl.o += -I$(src)' >> slimbus/Makefile
cp "$src"/drivers/dma/virt-dma.h "$src"/drivers/dma/dmaengine.h dma/
cp "$src"/drivers/dma/qcom/bam_dma.c dma/qcom/
cp "$src"/drivers/leds/leds-qti-flash.c "$src"/drivers/leds/leds.h .
cp "$src"/drivers/soc/qcom/sensors_ssc.c "$src"/net/qrtr/smd.c "$src"/net/qrtr/qrtr.h .
cp "$src"/drivers/char/adsprpc*.c "$src"/drivers/char/adsprpc*.h .
cp -R "$src"/net/bluetooth/bnep .
cp "$work/sources/device/peripherals/audio/marble-pd-mapper.c" "$src/drivers/soc/qcom/pdr_internal.h" .
cat > Kbuild <<'KBUILD'
obj-m += marble-pd-mapper.o btpower.o hci_vhci.o leds-qti-flash.o sensors_ssc.o qrtr-smd.o frpc-adsprpc.o bnep/
obj-m += slimbus/ bt_fm_slim.o dma/qcom/bam_dma.o
bt_fm_slim-y := btfm_slim.o btfm_slim_codec.o btfm_slim_slave.o
qrtr-smd-y := smd.o
frpc-adsprpc-y := adsprpc.o
frpc-adsprpc-$(CONFIG_COMPAT) += adsprpc_compat.o
KBUILD
export PATH="$out/host-tools:$android/prebuilts/clang/host/linux-x86/clang-r536225/bin:$PATH"
make -j3 -C "$src" O="$out" M="$PWD" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    HOSTCC=gcc HOSTCXX=g++ OBJDUMP="$work/llvm-objdump-kbuild" CONFIG_LTO_CLANG_THIN= CONFIG_BT_BNEP=m \
    KCFLAGS='-DCONFIG_BT_BNEP_MC_FILTER=1 -DCONFIG_BT_BNEP_PROTO_FILTER=1' modules
