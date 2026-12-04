#!/usr/bin/env bash
set -euo pipefail

android=$(realpath "${1:?Pass the matched Android source tree as used inside the kernel build environment}")
kernel_out=$(realpath "${2:?Pass the prepared matched kernel output with Module.symvers and host-tools}")
build=$(realpath -m "${3:?Pass a dedicated CLD build directory}")
output=$(realpath -m "${4:?Pass the destination .ko path}")
wlan="$android/kernel/xiaomi/sm8450-modules/qcom/opensource/wlan"
module="$build/qcacld-3.0"
toolchain="$android/prebuilts/clang/host/linux-x86/clang-r536225/bin"

test -s "$kernel_out/Module.symvers"
test -x "$toolchain/clang"
mkdir -p "$build"
if [[ ! -e "$module" ]]; then cp -a "$wlan/qcacld-3.0" "$module"; fi
if [[ ! -e "$build/qca-wifi-host-cmn" ]]; then
    cp -a "$wlan/qca-wifi-host-cmn" "$build/qca-wifi-host-cmn"
fi
ln -sfnT ../qca-wifi-host-cmn "$module/cmn"
ln -sfnT "$wlan/fw-api" "$build/fw-api"
export PATH="$kernel_out/host-tools:$toolchain:$PATH"

# The external module's original ThinLTO link path made the ARM64 BTI/CFI
# jump-table target land 4 bytes past the expected entry. Override kbuild for
# this invocation. Keep the matched kernel's generated config and CFI ABI.
make -j"${JOBS:-4}" CONFIG_LTO_CLANG_THIN= \
    -C "$android/kernel/xiaomi/sm8450" O="$kernel_out" M="$module" \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 HOSTCC=gcc HOSTCXX=g++ CONFIG_QCA_CLD_WLAN=m \
    WLAN_ROOT="$module" WLAN_COMMON_INC="$module/cmn" WLAN_FW_API="$build/fw-api" \
    WLAN_PROFILE=qca6490 MODNAME=qca_cld3_qca6490 DEVNAME=qca6490 BOARD_PLATFORM=taro modules
ko="$module/qca_cld3_qca6490.ko"
test -s "$ko"
case "$(modinfo -F vermagic "$ko")" in
    '5.10.245-gki-g992742f9cdcc '*) ;;
    *) echo 'Unexpected QCA6490 kernel ABI' >&2; exit 1 ;;
esac
install -D -m 0644 "$ko" "$output"
sha256sum "$output"
