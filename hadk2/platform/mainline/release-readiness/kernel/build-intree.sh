#!/bin/bash
# Use original in-tree paths and exact config. Feed release Module.symvers
# to the original modpost, because this isolated tree does not have vmlinux.o.
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export PATH=/usr/lib/llvm-19/bin:$PATH LC_ALL=C
scratch=$PWD
review=$(realpath -e "$1")
dev=drivers/media/platform/qcom/iris
echo "974636622debee1d29d8aa1b7d5527ac6fb42383d941e1058d66e6a5c530f064  Module.symvers"|sha256sum -c -
if [ ! -e kernel-tree ];then cp -a --reflink=auto "$review/linux" kernel-tree;fi
diff -q "$review/linux/$dev/iris_hfi_gen2_command.c" kernel-tree/"$dev/iris_hfi_gen2_command.c"
diff -q "$review/linux/$dev/iris_hfi_gen2.c" kernel-tree/"$dev/iris_hfi_gen2.c"
cat > modpost-paired <<'INNER'
#!/bin/sh
set -eu
exec scripts/mod/modpost -i "$PAIRED_SYMVERS" "$@"
INNER
chmod 755 modpost-paired
export PAIRED_SYMVERS="$scratch/Module.symvers"
cd kernel-tree
cp "$review/running-config.log" .config
build=(make -s -j1 ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS)
"${build[@]}" modules_prepare
scripts/diffconfig "$review/running-config.log" .config > "$scratch/intree.diff"
[ ! -s "$scratch/intree.diff" ]
for version in stock delta;do
 if [ "$version" = delta ];then patch -p1 --fuzz=0 --batch < "$scratch/0001-iris-vpu20-properties.patch";fi
 "${build[@]}" MODPOST="$scratch/modpost-paired" "$dev/qcom-iris.ko"
 llvm-strip -g "$dev/qcom-iris.ko" -o "$scratch/$version.ko"
 sha256sum "$scratch/$version.ko"
 llvm-readelf -n "$scratch/$version.ko"|grep "Build ID"
 modinfo "$scratch/$version.ko" |grep -E '^(intree|vermagic|depends):'
 diff -u <(llvm-nm -u "$scratch/release.ko"|sort) <(llvm-nm -u "$scratch/$version.ko"|sort)
 diff -u <(modinfo "$scratch/release.ko"|tail -n+2) <(modinfo "$scratch/$version.ko"|tail -n+2)
done
cd "$scratch"
cmp -s release.ko stock.ko && echo intree_reference=byte_identical || echo intree_reference=diff
