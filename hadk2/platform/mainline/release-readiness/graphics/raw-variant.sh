#!/bin/bash
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export PYTHONHASHSEED=0 LC_ALL=C CC=gcc-13 CXX=g++-13 SOURCE_DATE_EPOCH=1797552000 PYTHONPATH=$PWD/mesonlib
[[ "$PWD" == /var/tmp/marble-kabi.*/frames/turnip ]]
d=mesa-26.1.0
src=src/freedreno/vulkan/tu_cmd_buffer.cc
target=src/freedreno/vulkan/libvulkan_freedreno.so
cmp br.so "build/$target"
sha256sum -c variants.sha256
python3 -B turnip-raw.py "$d/$src" > raw.patch
patch --batch --fuzz=0 -d "$d" -p1 < raw.patch
sha256sum "$d/$src"
ninja -C build -j1 "$target"
cp "build/$target" raw.so
readelf -d raw.so|grep -E 'NEEDED|RPATH|RUNPATH' > raw.libs
nm -DP --defined-only raw.so |awk '{print $1,$2}'|sort > raw.exports
cmp raw.libs reference.libs
cmp raw.exports reference.exports
sha256sum raw.so
