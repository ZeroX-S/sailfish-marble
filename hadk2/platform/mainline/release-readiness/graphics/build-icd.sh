#!/bin/bash
# Native ARM64 diagnostic ICD build only, paired with the known Zink front end.
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export PYTHONHASHSEED=0 LC_ALL=C SOURCE_DATE_EPOCH=1797552000
[[ "$PWD" == /var/tmp/marble-kabi.*/frames/turnip ]]
echo 'a5095e6dc2986c78f0cef4c5555dc803e93b6bfe5670e991f9e8bd49395bae19  mesa.tar.xz'|sha256sum -c -
[ ! -e mesa-26.1.0 ] && [ ! -e build ]||exit 2
tar -xf mesa.tar.xz --no-same-owner
export CC=gcc-13 CXX=g++-13
"$CC" --version|head -1
echo "82c6818dc81743c96de3a458f06175776ebfde4081195ea31ea6971838f25e38  meson.whl"|sha256sum -c -
python3 -m zipfile -e meson.whl mesonlib
export PYTHONPATH=$PWD/mesonlib
python3 -m mesonbuild.mesonmain --version
python3 -m mesonbuild.mesonmain setup build mesa-26.1.0 --prefix=/marble-gpu --libdir=lib --buildtype=release -Db_ndebug=true -Dplatforms=wayland \
 -Dgallium-drivers= -Dvulkan-drivers=freedreno -Dfreedreno-kmds=msm,kgsl -Dllvm=disabled -Dglx=disabled \
 -Degl=disabled -Dgles1=disabled -Dgles2=disabled -Dgbm=disabled -Dglvnd=disabled -Dbuild-tests=false
ninja -C build -j1 src/freedreno/vulkan/libvulkan_freedreno.so
cp build/src/freedreno/vulkan/libvulkan_freedreno.so reference.so
readelf -d reference.so |grep NEEDED
sha256sum reference.so
