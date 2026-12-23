#!/bin/bash
# Fresh, non-installing ARM64 build from verified sources in this directory.
# The loader is the original pinned AArch64 Vulkan loader from the prior port.
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export PYTHONHASHSEED=0 LC_ALL=C SOURCE_DATE_EPOCH=1797552000 TZ=UTC
export CC=gcc-13 CXX=g++-13
name=${1:?fresh build name}
[[ "$name" =~ ^stack[0-9]+$ ]] && [ ! -e "$name" ] ||exit 2
[ "$(uname -m)" = aarch64 ]
sha256sum -c --quiet - <<'HASHES'
a5095e6dc2986c78f0cef4c5555dc803e93b6bfe5670e991f9e8bd49395bae19  mesa.tar.xz
82c6818dc81743c96de3a458f06175776ebfde4081195ea31ea6971838f25e38  meson.whl
1384294a60185c780fb324dfa87fc3367bdd6e4f71a8307a52c329ca2bcafe0a  ../mesa/libvulkan.so.1
HASHES
sha256sum -c --quiet patches.sha256
mkdir -m700 "$name"
p=$PWD
cd "$name"
tar -xf "$p/mesa.tar.xz" --no-same-owner
python3 -m zipfile -e "$p/meson.whl" mesonlib
export PYTHONPATH=$PWD/mesonlib
for patch in mesa-wayland-kopper-no-render-node.patch turnip-ccu-br.patch turnip-raw-br.patch;do
 patch --batch --fuzz=0 -d mesa-26.1.0 -p1 < "$p/$patch"
done
echo '28312433de8d2c4ee1bb5a9961f5b6f7634d7a7967c071dcb4637a35f5fae61c  mesa-26.1.0/src/freedreno/vulkan/tu_cmd_buffer.cc'|sha256sum -c -
python3 -m mesonbuild.mesonmain setup build mesa-26.1.0 --prefix=/usr/libexec/marble-turnip --libdir=lib --buildtype=release --wrap-mode=nofallback \
 -Db_ndebug=true -Dplatforms=wayland -Dgallium-drivers=softpipe,zink -Dvulkan-drivers=freedreno -Dfreedreno-kmds=msm,kgsl \
 -Dllvm=disabled -Dglx=disabled -Degl=enabled -Dgles1=disabled -Dgles2=enabled -Dgbm=enabled -Dglvnd=disabled -Dbuild-tests=false
ninja -C build -j1 src/freedreno/vulkan/libvulkan_freedreno.so src/egl/libEGL.so.1.0.0 src/gbm/libgbm.so.1.0.0 src/mesa/glapi/es2api/libGLESv2.so.2.0.0
mkdir -p lib
cp "$p/../mesa/libvulkan.so.1" lib/
for lib in libEGL.so.1.0.0 libgbm.so.1.0.0 libGLESv2.so.2.0.0 libgallium-26.1.0.so libvulkan_freedreno.so;do
 mapfile -t hits < <(find build/src -type f -name "$lib")
 [ "${#hits[@]}" = 1 ] || exit 12
 soname=$(readelf -d "${hits[0]}"|awk -F'[][]' '/SONAME/{print $2}')
 [[ "$soname" = lib*.so* && "$soname" != */* ]]
 cp "${hits[0]}" "lib/$soname"
done
(cd lib
 for file in *;do
  readelf -h "$file"|grep -q 'AArch64'
  readelf -d "$file" |grep -E 'NEEDED|RUNPATH|RPATH' >> ../deps.txt
 done
 sha256sum * > ../runtime.sha256)
cat runtime.sha256
echo "mesa_full=compiled"
