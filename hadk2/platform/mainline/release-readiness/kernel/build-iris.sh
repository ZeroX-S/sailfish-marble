#!/bin/bash
# Standalone, offline comparison against the released 7.2.8 ARM64 ABI.
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export PATH=/usr/lib/llvm-19/bin:$PATH LC_ALL=C
review=$(realpath -e "$1")
here=$PWD
src="$review/linux"
path=drivers/media/platform/qcom/iris
[ ! -e obj ]
mkdir obj
tar --zstd -xOf "$review/modules-7.2.8-uncompressed.tar.zst" lib/modules/7.2.8/kernel/"$path"/qcom-iris.ko > release.ko
echo '41c53ee422c541b423148aed0b1e0fae61a259b400ca0c9f3f539949220d311e  release.ko'|sha256sum -c -
cp "$review/running-config.log" obj/.config
cp Module.symvers obj/
make_kernel=(make -s -C "$src" ARCH=arm64 LLVM=1 O="$here/obj" KBUILD_BUILD_VERSION=8-postmarketOS)
"${make_kernel[@]}" -j1 modules_prepare
"$src/scripts/diffconfig" "$review/running-config.log" obj/.config >config.diff
[ ! -s config.diff ]
for mode in control candidate;do
 mkdir -p "$mode/drivers/media/platform/qcom"
 cp -a "$src/$path" "$mode/$path"
 if [ "$mode" = candidate ];then
   patch -p1 --batch --fuzz=0 -d candidate < 0001-iris-vpu20-properties.patch
 fi
 "${make_kernel[@]}" -j1 M="$here/$mode/$path" modules
 llvm-strip -g "$mode/$path/qcom-iris.ko" -o "$mode.ko"
 diff -u <(llvm-nm -u release.ko|sort) <(llvm-nm -u "$mode.ko"|sort)
 [ "$(modinfo -F vermagic "$mode.ko")" = "$(modinfo -F vermagic release.ko)" ]
 [ "$(modinfo -F depends "$mode.ko")" = "$(modinfo -F depends release.ko)" ]
 sha256sum "$mode.ko"
 llvm-readelf -n "$mode.ko"|grep 'Build ID'
done
for item in release control candidate;do
 for sec in .text .rodata .data;do
   llvm-objcopy --dump-section "$sec=$item$sec" "$item.ko" /dev/null
 done
done
for sec in .text .rodata .data;do
 if cmp -s "release$sec" "control$sec";then echo "control_match=$sec";else echo "control_mismatch=$sec";fi
done
[ ! -e "$src/$path/iris_hfi_gen2.c.orig" ]
echo offline_build=complete
