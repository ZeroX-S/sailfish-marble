#!/bin/bash
# Offline only. Does not create flash images or copy anything to the phone.
set -euo pipefail
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH GIT_CEILING_DIRECTORIES="$PWD"
export KBUILD_BUILD_TIMESTAMP='Mon Dec  1 00:00:00 UTC 2026'
export KBUILD_BUILD_USER=marble KBUILD_BUILD_HOST=marble-hadk
export LOCALVERSION=-marble-hadk1
[ "$(make -s -C linux O="$PWD/obj" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS kernelrelease)" = 7.2.8-marble-hadk1 ]
[ -f obj/.config ]
grep -Fxq 'CONFIG_MODVERSIONS=y' obj/.config
sha256sum --quiet -c rebuild/patch-order.sha256
date -u '+started=%FT%TZ'
trap 'rc=$?;echo "result=$rc";date -u "+ended=%FT%TZ"' EXIT
make -C linux O="$PWD/obj" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS -j4 Image modules qcom/sm8475-xiaomi-marble.dtb
linux/scripts/extract-ikconfig obj/arch/arm64/boot/Image |cmp - obj/.config
linux/scripts/diffconfig new-abi/.config obj/.config > built-config.diff
[ ! -s built-config.diff ]
grep -Fx '7.2.8-marble-hadk1' obj/include/config/kernel.release
echo "built_modules=$(find obj -type f -name '*.ko'|wc -l)"
sha256sum obj/{.config,Module.symvers,System.map,arch/arm64/boot/Image,arch/arm64/boot/dts/qcom/sm8475-xiaomi-marble.dtb} > built.sha256
cat built.sha256
echo 'linux_build=pass'
