#!/bin/bash
# Independent offline MCE ABI profile. Neither the existing builder output
# nor the phone is a destination for module installation.
set -euo pipefail
export PATH=/usr/lib/llvm-19/bin:$PATH LC_ALL=C
export KBUILD_BUILD_TIMESTAMP='Mon Dec  1 00:00:00 UTC 2026'
export KBUILD_BUILD_USER=marble KBUILD_BUILD_HOST=marble-hadk LOCALVERSION=-marble-hadk2
base=$PWD
out=$base/power-abi
release=7.2.8-marble-hadk2
[[ "$base" = /var/tmp/marble-kabi.* && -d "$out" && ! -L "$out" && ! -e "$out/obj" ]]
[ "$(cat obj/include/config/kernel.release)" = 7.2.8-marble-hadk1 ]
(cd linux;sha256sum -c --quiet ../board/overlay.sha256)
(cd board/external;sha256sum -c --quiet ../external.sha256)
cmp new-abi/.config obj/.config
(cd release-tree;sha256sum -c --quiet SHA256SUMS)
cmp obj/arch/arm64/boot/Image release-tree/metadata/Image
trap 'rc=$?;echo "power_build_result=$rc";date -u "+ended=%FT%TZ"' EXIT
date -u '+started=%FT%TZ'
cp -a --reflink=auto obj "$out/obj"
cd "$out"
mkdir -p board/external
(cd ../board/external; cut -c67- ../external.sha256 |tar -cf - -T -) | tar -C board/external -xf -
(cd board/external;sha256sum -c --quiet ../../../board/external.sha256)
"$base/linux/scripts/kconfig/merge_config.sh" -m -O obj "$base/new-abi/.config" mce-suspend.fragment >config-merge.log
b=(make -C "$base/linux" O="$out/obj" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS -j4)
"${b[@]}" olddefconfig
"$base/linux/scripts/diffconfig" "$base/new-abi/.config" obj/.config >power.diff
cmp "$base/power/power.diff" power.diff
grep -Fxq CONFIG_PM_AUTOSLEEP=y obj/.config
grep -Fxq CONFIG_PM_WAKELOCKS=y obj/.config
grep -Fxq '# CONFIG_PM_USERSPACE_AUTOSLEEP is not set' obj/.config
grep -Fxq CONFIG_MODVERSIONS=y obj/.config
perl ../ref/mer_verify_kernel_config obj/.config > board-check.log
"${b[@]}" Image modules qcom/sm8475-xiaomi-marble.dtb
"$base/linux/scripts/extract-ikconfig" obj/arch/arm64/boot/Image |cmp - obj/.config
grep -Fx "$release" obj/include/config/kernel.release
for grp in board front rear focus goodix snapshot kgsl;do
 args=()
 if [ "$grp" = kgsl ];then args+=("KERNEL_SRC=$base/linux" CONFIG_QCOM_KGSL=m);fi
 "${b[@]}" M="$out/board/external/$grp" "${args[@]}" modules
done
tmp=$(mktemp -d "$out/precommit.XXXXXXXX")
"${b[@]}" modules_install INSTALL_MOD_PATH="$tmp" INSTALL_MOD_STRIP=1 DEPMOD=true
tree="$tmp/lib/modules/$release"
[ -d "$tree/kernel" ]
for link in build source;do if [ -L "$tree/$link" ];then unlink "$tree/$link";fi;done
find "$tree" -name '*.ko.zst' -type f -print0 | xargs -r -0 -P4 -n1 zstd -dq --rm --
[ -z "$(find "$tree" -name '*.ko.*' -print -quit)" ]
mkdir -p "$tree"/{extra,updates}
for grp in board front rear focus goodix snapshot kgsl;do
 for mod in board/external/"$grp"/*.ko;do
  target=extra
  if [[ $grp = board || $grp = kgsl ]];then target=updates;fi
  llvm-strip -g -o "$tree/$target/${mod##*/}" "$mod"
 done
done
cp obj/Module.symvers "$tmp/Module.symvers"
for sym in board/external/*/Module.symvers;do cat "$sym" >> "$tmp/Module.symvers";done
depmod -b "$tmp" -e -E "$tmp/Module.symvers" "$release" >depmod-crc.log 2>&1
depmod -b "$tmp" -e -F obj/System.map "$release" >depmod-system.log 2>&1
if [ -s depmod-crc.log ] || [ -s depmod-system.log ];then head -18 depmod-{crc,system}.log;exit 3;fi
python3 ../rebuild/check-kernel-module-crcs.py "$tmp/Module.symvers" "$tree" --require-all |tee board-crcs.log
sed 's/marble-hadk1/marble-hadk2/g' ../rebuild/validate-tree.py >validate-tree.py
python3 validate-tree.py "$tmp" ../current-boundaries.log ../module-summary.json |tee board-coverage.log
mkdir -p "$tmp/metadata"
cp obj/{.config,System.map,arch/arm64/boot/Image,arch/arm64/boot/dts/qcom/sm8475-xiaomi-marble.dtb} "$tmp/metadata"
cp board-check.log board-crcs.log board-coverage.log power.diff "$tmp/metadata"
(cd "$tmp";find lib metadata Module.symvers coverage.json -type f -print0|LC_ALL=C sort -z |xargs -0 sha256sum > SHA256SUMS;sha256sum -c --quiet SHA256SUMS)
[ ! -e release-tree ]
mv "$tmp" release-tree
(cd ../release-tree;sha256sum -c --quiet SHA256SUMS)
echo "power_abi=pass|device_booted=0"
