#!/bin/bash
# No device operations. Run only in the isolated build VM.
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH LOCALVERSION=-marble-pm-check
k=$PWD/linux
cd power
sha256sum -c - <<'SUM'
62c301e8045a3357347421564b18f07efc5dbdf94da993f999396e686f28ab8c  libwakelock.c
c42e9e14430234d228aa7b798e5db0d0dd31f855eedbcd0e0aa5d4c37cd45192  libwakelock.h
5bf8414ef2f2d08c244ec5b11ef3a1317163ba57099a4e58e3183ae267871a93  musl-compatibility.h
SUM
gcc -Wall -Wextra -Werror -O2 -fsanitize=address,undefined -g check-wakelock.c -o test-model
if nm -D test-model|grep -Eq '[[:space:]]U (open|access|write|close)(@|$)';then exit 4;fi
for i in $(seq 0 31);do ./test-model "$i";done > mce-replay.log
grep -E 'mock_mask=(0|3|7|11|23)\|' mce-replay.log
mkdir -p obj
"$k/scripts/kconfig/merge_config.sh" -m -O obj ../new-abi/.config mce-suspend.fragment >config-merge.log
b=(make -s -C "$k" O="$PWD/obj" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS -j1)
"${b[@]}" olddefconfig
"$k/scripts/diffconfig" ../new-abi/.config obj/.config >power.diff
cat power.diff
grep -Fx CONFIG_PM_AUTOSLEEP=y obj/.config
grep -Fx CONFIG_PM_WAKELOCKS=y obj/.config
grep -Fx '# CONFIG_PM_USERSPACE_AUTOSLEEP is not set' obj/.config
perl ../ref/mer_verify_kernel_config obj/.config > mer.log
"${b[@]}" kernel/power/{main,autosleep,wakelock}.o drivers/base/power/wakeup.o
for f in kernel/power/{main,autosleep,wakelock}.o drivers/base/power/wakeup.o;do
 llvm-readelf -h "obj/$f"|grep 'Machine:.*AArch64'
 sha256sum "obj/$f"
done
llvm-nm obj/kernel/power/main.o|grep -e 'autosleep.*attr' -e 'wake_.*attr' |head -7
echo 'suspend_check=offline-objects-only|device_sleep_requested=0'
