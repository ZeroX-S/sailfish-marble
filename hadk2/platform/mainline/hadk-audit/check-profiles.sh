#!/bin/bash
# Compare installed r56, mandatory fixes, optional networking and new-ABI profiles.
set -euo pipefail
export PATH=/usr/lib/llvm-19/bin:$PATH LC_ALL=C
cd "$1"
for profile in extended new-abi; do
    extra=()
    if [ "$profile" = new-abi ];then extra=(new-abi.fragment);fi
    mkdir -p "$profile"
    linux/scripts/kconfig/merge_config.sh -m -O "$profile" running-config.log hadk-7.2.8.fragment optional-network.fragment "${extra[@]}" > "$profile/merge.log"
    make -s -C linux O="$PWD/$profile" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS olddefconfig
    linux/scripts/diffconfig running-config.log "$profile/.config" > "$profile/diff"
    rc=0;perl ref/mer_verify_kernel_config "$profile/.config" > "$profile/result" 2>"$profile/stderr" || rc=$?
    echo "$rc" > "$profile/rc"
    [ "$rc" = 0 ]
    grep -Fxq '# CONFIG_CIFS_ALLOW_INSECURE_LEGACY is not set' "$profile/.config"
    grep -Fxq 'CONFIG_QCOM_QSEECOM_COMPAT=y' "$profile/.config"
    grep -Fxq 'CONFIG_PHY_QCOM_MIPI_CSI2=m' "$profile/.config" || grep -Fxq 'CONFIG_PHY_QCOM_MIPI_CSI2=y' "$profile/.config"
    echo "profile=$profile errors=$(grep -c '^ERROR' "$profile/result" || :) warnings=$(grep -c '^WARNING' "$profile/result" || :)"
done
