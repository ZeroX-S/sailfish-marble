#!/bin/sh
# Run in marble-android-builder. Keep all Kbuild output in the fingerprint work area.
set -eux
w=/work/build-fingerprint
kernel=/work/marble-core-pidns
tree=/work/android-source/kernel/xiaomi/sm8450
sub=drivers/input/fingerprint/goodix_tee
test "$(cat "$kernel/include/config/kernel.release")" = 5.10.245-gki-g992742f9cdcc
grep -qx CONFIG_FINGERPRINT_GOODIX_TEE=m "$kernel/.config"
mkdir -p "$w/tmp"
if [ ! -d "$w/paired" ]; then cp -a "$kernel" "$w/paired"; fi
# Scope Git ownership trust to the verified paired source for setlocalversion.
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0="$tree"
export GIT_OPTIONAL_LOCKS=0
test "$(git -C "$tree" rev-parse --short=12 HEAD)" = 992742f9cdcc
cmp "$kernel/.config" "$w/paired/.config"
cmp "$kernel/vmlinux.symvers" "$w/paired/vmlinux.symvers"
# The paired output includes a ThinLTO version. Force a full in-tree rebuild.
rm -f "$w/paired/$sub/"*.o "$w/paired/$sub/"*.ko
export TMPDIR="$w/tmp"
export PATH="$kernel/host-tools:/work/android-source/prebuilts/clang/host/linux-x86/clang-r536225/bin:$PATH"
make -C "$tree" O="$w/paired" ARCH=arm64 LLVM=1 LLVM_IAS=1 HOSTCC=gcc HOSTCXX=g++ \
    OBJDUMP="$w/src/llvm-objdump-kbuild" CONFIG_LTO_CLANG_THIN= -j3 "$sub/goodix_tee.ko"
cmp "$kernel/.config" "$w/paired/.config"

