#!/bin/bash
# Phase two runs only inside the private builder after a completed base build.
# No phone tools, image repacking, system-root module install or boot actions.
set -euo pipefail
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH GIT_CEILING_DIRECTORIES="$PWD"
export KBUILD_BUILD_TIMESTAMP='Mon Dec  1 00:00:00 UTC 2026'
export KBUILD_BUILD_USER=marble KBUILD_BUILD_HOST=marble-hadk LOCALVERSION=-marble-hadk1
release=7.2.8-marble-hadk1
ws=$PWD
[[ "$ws" = /var/tmp/marble-kabi.* ]] && [[ ! -L linux && ! -L obj ]] || exit 1
trap 'rc=$?;echo "board_result=$rc";date -u "+ended=%FT%TZ"' EXIT
[ "$(cat obj/include/config/kernel.release)" = "$release" ]
grep -Fxq 'linux_build=pass' build.log
grep -Fxq 'result=0' build.log
(cd object-work;sha256sum -c --quiet objects.sha256)
(cd board/overlay;sha256sum -c --quiet ../overlay.sha256)
(cd board/external;sha256sum -c --quiet ../external.sha256)
[ ! -e release-tree ]
if [ ! -e base-complete.sha256 ];then
 sha256sum -c built.sha256
 mkdir -p base-only
 cp obj/{.config,Module.symvers,System.map,arch/arm64/boot/Image,arch/arm64/boot/dts/qcom/sm8475-xiaomi-marble.dtb} base-only/
 (cd base-only;sha256sum .config Module.symvers System.map Image sm8475-xiaomi-marble.dtb) >base-complete.sha256
fi
(cd base-only;sha256sum -c --quiet ../base-complete.sha256)
# Preserve the pinned exact source outside this scratch build. Force a fresh
# timestamp on every overlaid header, even when its source mtime is older.
while read -r h file;do
 [[ "$file" = ./drivers/* || "$file" = ./include/* || "$file" = ./sound/* ]] ||exit 2
 install -Dm644 "board/overlay/$file" "linux/$file"
done <board/overlay.sha256
(cd linux;sha256sum -c --quiet ../board/overlay.sha256)
b=(make -C "$ws/linux" O="$ws/obj" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS -j4)
"${b[@]}" Image modules qcom/sm8475-xiaomi-marble.dtb
linux/scripts/extract-ikconfig obj/arch/arm64/boot/Image |cmp - obj/.config
linux/scripts/diffconfig new-abi/.config obj/.config > board-config.diff
[ ! -s board-config.diff ]
grep -Fxq CONFIG_MODVERSIONS=y obj/.config
grep -Fxq CONFIG_QCOM_QSEECOM_COMPAT=y obj/.config
grep -Fxq CONFIG_OVERLAY_FS=y obj/.config
perl ref/mer_verify_kernel_config obj/.config > board-check.log
echo "board_config=pass|release=$release|warnings=$(grep -c '^WARNING' board-check.log||:)"
for grp in board front rear focus goodix snapshot kgsl;do
 args=()
 if [ "$grp" = kgsl ];then args+=("KERNEL_SRC=$ws/linux" CONFIG_QCOM_KGSL=m);fi
 "${b[@]}" M="$ws/board/external/$grp" "${args[@]}" modules
done
tmp=$(mktemp -d "$ws/board-modules.XXXXXXXX")
trap 'rc=$?;echo "board_result=$rc";date -u "+ended=%FT%TZ"; if [[ $rc = 0 ]];then rm -rf -- "$tmp";else echo "stage_dir=$tmp";fi' EXIT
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
python3 rebuild/check-kernel-module-crcs.py "$tmp/Module.symvers" "$tree" --require-all |tee board-crcs.log
python3 rebuild/validate-tree.py "$tmp" current-boundaries.log module-summary.json |tee board-coverage.log
mkdir -p "$tmp/metadata"
cp obj/{.config,System.map,arch/arm64/boot/Image,arch/arm64/boot/dts/qcom/sm8475-xiaomi-marble.dtb} "$tmp/metadata"
cp board-check.log board-crcs.log board-coverage.log board-config.diff "$tmp/metadata"
(cd "$tmp";find lib metadata Module.symvers coverage.json -type f -print0|LC_ALL=C sort -z |xargs -0 sha256sum > SHA256SUMS;sha256sum -c --quiet SHA256SUMS)
mv "$tmp" release-tree
echo "acceptance=offline-only|device_booted=no|handoff=not-packaged"
