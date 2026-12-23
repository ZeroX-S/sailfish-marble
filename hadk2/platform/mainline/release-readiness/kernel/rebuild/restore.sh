#!/bin/bash
# Start with the exact pmaports-patched source, not the inspection-only tree
# which has two extra Kconfig declarations but no associated drivers.
set -euo pipefail
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH GIT_CEILING_DIRECTORIES="$PWD"
src=/var/lib/marble-hadk/halium-api32/mainline-validation/exact-source/linux-7.2.8
[ ! -e linux ]
cp -a --reflink=auto "$src" linux
[ ! -e linux/.config ]
patches=(camera-7.2.8/0*.patch dpu-sde-7.2.8/0*.patch bluetooth/marble-wcn6855-uart-{clock,rts}.patch
 patches/{ipa_modem,sm8475-xiaomi-marble,ipa_tx_sg,marble-dt-r56,ir-spi-optional-supply,goodix-gt9916-dt2w,marble-wcd88261-r56}.patch
 r56.7-fingerprint/qseecom/patches/000*.patch 0001-iris-vpu20-properties.patch)
sha256sum "${patches[@]}" > patch-order.sha256
for f in "${patches[@]}";do
 echo "applying=$f"
 git -C linux apply --check "$PWD/$f"
 git -C linux apply --whitespace=nowarn "$PWD/$f"
done
echo "patches_applied=${#patches[@]}"
