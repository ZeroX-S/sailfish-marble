#!/bin/bash
# Only the ICD is changed. Abort when the same source or ABI is not available.
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export PATH=/usr/bin:/bin LC_ALL=C CC=gcc-13 CXX=g++-13 SOURCE_DATE_EPOCH=1797552000
[[ "$PWD" = /var/tmp/marble-kabi.*/frames/turnip ]]
export PYTHONPATH=$PWD/mesonlib
file=src/freedreno/vulkan/tu_cmd_buffer.cc
target=src/freedreno/vulkan/libvulkan_freedreno.so
[ -s reference.so ] && [ ! -e br.so ] || exit 2
cmp "build/$target" reference.so
python3 -B turnip-candidate.py "mesa-26.1.0/$file" | cmp - turnip-ccu-br.patch
cp "mesa-26.1.0/$file" reference.cc
patch --batch --fuzz=0 -d mesa-26.1.0 -p1 < turnip-ccu-br.patch
sha256sum reference.cc "mesa-26.1.0/$file"
ninja -C build -j1 "$target"
cp "build/$target" br.so
for p in reference br;do
 file "$p.so"
 readelf -h "$p.so"|grep AArch64
 readelf -d "$p.so" |grep -E 'NEEDED|RPATH|RUNPATH' > "$p.libs"
 nm -DP --defined-only "$p.so"|awk '{print $1,$2}'|sort > "$p.exports"
 grep -q 'vk_icdGetInstanceProcAddr' "$p.exports"
 grep -aFq '/dev/kgsl-3d0' "$p.so"
 if readelf -d "$p.so"|grep -qE 'RPATH|RUNPATH|TEXTREL';then exit 6;fi
done
cmp reference.libs br.libs
cmp reference.exports br.exports
sha256sum reference.so br.so >variants.sha256
cat variants.sha256
echo 'turnip_variants=built'
