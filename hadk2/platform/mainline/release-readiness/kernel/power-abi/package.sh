#!/bin/bash
# Run within the Linux builder. Derive the exact existing ABI gates in a
# separate directory for the distinct kernel version, after the power build.
set -euo pipefail
export LC_ALL=C
base=$PWD
[[ "$base" = /var/tmp/marble-kabi.* ]]
cd power-abi
grep -Fxq 'power_build_result=0' build.log
grep -q '^abi_gate=pass|modules=1393|hardware_names=138|' board-coverage.log
grep -q 'crc_mismatches=0|fully_matched_kernel_imports=1393|' board-crcs.log
cmp power.diff ../power/power.diff
[ ! -s depmod-crc.log ] && [ ! -s depmod-system.log ] || exit 2
[ ! -e rebuild ]
mkdir rebuild
for src in candidate.spec package.sh loaders.py stage-loaders.sh;do
 sed -e 's/marble-hadk1/marble-hadk2/g' -e 's/board_result=0/power_build_result=0/g' -e 's/follow\.log/build.log/g' "../rebuild/$src" > "rebuild/$src"
done
cp ../rebuild/loader-index.json rebuild/
cp -a ../inventory .
bash rebuild/stage-loaders.sh >staging.log
bash rebuild/package.sh >package.log 2>&1 || { tail -15 package.log;exit 3; }
tail -3 package.log
