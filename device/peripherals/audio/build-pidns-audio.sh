#!/bin/sh
# Run inside the existing marble-android-builder container in Lima.
set -eux
work=/work/build-peripherals-p1p2
android=/work/android-source
kernel=$android/kernel/xiaomi/sm8450
external=$android/kernel/xiaomi/sm8450-modules
out=/work/marble-core-pidns
test "$(cat "$out/include/config/kernel.release")" = 5.10.245-gki-g992742f9cdcc
test "$(git -c safe.directory="$kernel" -C "$kernel" rev-parse HEAD)" = 992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0
test "$(git -c safe.directory="$external" -C "$external" rev-parse HEAD)" = eeab9528c72c99a6d54e8b5831f66f9f5bb329a7
export TMPDIR=$work/tmp HOME=$work/home
mkdir -p "$HOME" "$TMPDIR"
cd "$work"
if [ ! -d audio-kernel ]; then
    cp -R "$external/qcom/opensource/audio-kernel" audio-new
    patch --batch -d audio-new -p1 < audioreach-gpr-device-lifetime.patch
    patch --batch -d audio-new -p1 < swr-haptics-defer.patch
    mv audio-new audio-kernel
fi
# The incremental tree may predate the probe-order fix.
if ! patch --batch --force --reverse --dry-run --fuzz=0 -d audio-kernel -p1 < audio-pkt-probe-order.patch >/dev/null; then
    patch --batch --forward --fuzz=0 -d audio-kernel -p1 < audio-pkt-probe-order.patch
fi
export PATH="$out/host-tools:$android/prebuilts/clang/host/linux-x86/clang-r536225/bin:$PATH"
make -j4 -C "$kernel" O="$out" M="$work/audio-kernel" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    HOSTCC=gcc HOSTCXX=g++ OBJDUMP="$work/llvm-objdump-kbuild" CONFIG_LTO_CLANG_THIN= AUDIO_ROOT="$work/audio-kernel" \
    MODNAME=audio_dlkm BOARD_PLATFORM=taro TARGET_PRODUCT=marble CONFIG_SND_SOC_WAIPIO=m modules
