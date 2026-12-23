#!/bin/bash
set -euo pipefail
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH GIT_CEILING_DIRECTORIES="$PWD"
export KBUILD_BUILD_TIMESTAMP='Mon Dec  1 00:00:00 UTC 2026'
export KBUILD_BUILD_USER=marble KBUILD_BUILD_HOST=marble-hadk
export LOCALVERSION=-marble-hadk1
mkdir -p reference obj
cmp patch-order.sha256 rebuild/patch-order.sha256
sha256sum --quiet -c rebuild/patch-order.sha256
sha256sum -c - <<'SUMS'
3ec247e9802e966bddb2a74c760ee644cb5cc8d890a099f0fb6d8f1c0a5d3e2b  new-abi/.config
406111b56e05000cbe9f07c7e52511c84fe7087d57dc5c7d8b0d258452359be9  running-config.log
107198ef6f46624491e3407cbad47719f4fca9ba6ca6f48f66da2f415b33edb5  ref/mer_verify_kernel_config
SUMS
for out in reference obj;do
 cfg=running-config.log
 if [ "$out" = obj ];then cfg=new-abi/.config;fi
 cp "$cfg" "$out/.config"
 make -s -C linux O="$PWD/$out" LLVM=1 ARCH=arm64 KBUILD_BUILD_VERSION=8-postmarketOS olddefconfig
 linux/scripts/diffconfig "$cfg" "$out/.config" > "$out/olddef.diff"
 if [ -s "$out/olddef.diff" ];then head -24 "$out/olddef.diff";exit 1;fi
done
linux/scripts/diffconfig reference/.config obj/.config > new-abi.diff
perl ref/mer_verify_kernel_config obj/.config > check.log
echo "mer_errors=$(grep -c '^ERROR' check.log||:)|warnings=$(grep -c '^WARNING' check.log||:)"
for cfg in QCOM_QSEECOM_COMPAT=y PHY_QCOM_MIPI_CSI2=m MODVERSIONS=y OVERLAY_FS=y VIDEO_QCOM_IRIS=m;do grep -Fx "CONFIG_$cfg" obj/.config;done
grep -Fx '# CONFIG_CIFS_ALLOW_INSECURE_LEGACY is not set' obj/.config
v=$(make -s -C linux O="$PWD/obj" LLVM=1 ARCH=arm64 KBUILD_BUILD_VERSION=8-postmarketOS kernelrelease)
[ "$v" = 7.2.8-marble-hadk1 ]
echo "kernel_release=$v"
echo "prepared=pass"
