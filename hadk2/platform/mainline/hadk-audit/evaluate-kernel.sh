#!/bin/bash
# Run after prepare-kernel.sh. The driver declarations come from the released sources.
set -euo pipefail
export PATH=/usr/lib/llvm-19/bin:$PATH LC_ALL=C
cd "$1"
if ! grep -q '^config QCOM_QSEECOM_COMPAT$' linux/drivers/firmware/qcom/Kconfig; then
  awk '/^diff --git /{n++} n==1' 0002-qcom-qseecom-compat-and-heaps.patch |patch --batch --fuzz=0 -p1 -d linux
fi
for mode in reference candidate;do
 mkdir -p "$mode"
 cp running-config.log "$mode/.config"
 if [ "$mode" = candidate ]; then
   ./linux/scripts/kconfig/merge_config.sh -m -O candidate running-config.log hadk-7.2.8.fragment > candidate/merge.log
 fi
 make -s -C linux O="$PWD/$mode" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS olddefconfig
 linux/scripts/diffconfig running-config.log "$mode/.config" > "$mode/diff"
 rc=0
 perl ref/mer_verify_kernel_config "$mode/.config" > "$mode/result" 2>"$mode/stderr" || rc=$?
 echo "$rc" > "$mode/rc"
 echo "$mode checker=$rc errors=$(grep -c '^ERROR' "$mode/result" || :) warnings=$(grep -c '^WARNING' "$mode/result" || :)"
 grep '^ERROR' "$mode/result" || :
done
[ ! -s reference/diff ]
cat candidate/diff
