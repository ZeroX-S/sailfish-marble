#!/bin/bash
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH GIT_CEILING_DIRECTORIES="$PWD" LOCALVERSION=-marble-gunyah-test
k=$PWD/linux
w=$PWD/watchdog
v=$w/vendor
mkdir -p "$v" "$w/obj"
sudo -n -u marblebuild bash -ce '
 cd /var/lib/marble-hadk/android-source/kernel/xiaomi/sm8450
 [ "$(git rev-parse HEAD)" = 992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0 ]
 git archive HEAD drivers/virt/gunyah/gh_virt_wdt.c arch/arm64/configs/vendor/waipio_GKI.config
'|tar -xf - -C "$v"
grep -Fx 'CONFIG_GH_VIRT_WATCHDOG=m' "$v/arch/arm64/configs/vendor/waipio_GKI.config"
grep -F 'qcom,gh-watchdog' "$v/drivers/virt/gunyah/gh_virt_wdt.c"
cd "$w"
cp "$k/drivers/firmware/qcom/qcom_scm.c" original.c
cp "$k/drivers/watchdog/gunyah_wdt.c" .
cp "$k/drivers/firmware/smccc/smccc.c" .
mkdir -p patched/drivers/firmware/qcom
cp original.c patched/drivers/firmware/qcom/qcom_scm.c
patch --batch --fuzz=0 -p1 -d patched <0001-observe-gunyah-watchdog-discovery.patch
"$k/scripts/kconfig/merge_config.sh" -m -O obj ../new-abi/.config driver-check.fragment >merge.log
make_args=(make -s -C "$k" O="$w/obj" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS -j1)
"${make_args[@]}" olddefconfig
"$k/scripts/diffconfig" ../new-abi/.config obj/.config > driver.diff
cat driver.diff
[ "$(wc -l <driver.diff)" = 2 ]
grep -Fx CONFIG_GUNYAH_WATCHDOG=m obj/.config
grep -Fx '# CONFIG_WATCHDOG_NOWAYOUT is not set' obj/.config
"${make_args[@]}" drivers/watchdog/gunyah_wdt.o
llvm-readelf -h obj/drivers/watchdog/gunyah_wdt.o |grep 'Machine:.*AArch64'
# Compile the diagnostic SCM object in its own directory, never in the
# kernel tree being built. Keep the exact in-tree defines and relative headers.
cp -a "$k/drivers/firmware/qcom/." patched/drivers/firmware/qcom/
patch --batch --fuzz=0 -p1 -d patched <0001-observe-gunyah-watchdog-discovery.patch
dir=$w/patched/drivers/firmware/qcom
"${make_args[@]}" M="$dir" qcom_scm.o
llvm-readelf -h "$dir/qcom_scm.o" |grep 'Machine:.*AArch64'
sha256sum obj/drivers/watchdog/gunyah_wdt.o patched/drivers/firmware/qcom/qcom_scm.o
echo 'gunyah_test=objects_only|hardware_armed=0'
