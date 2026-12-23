#!/usr/bin/env bash
export COPYFILE_DISABLE=1
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
source_dir=$(realpath "${1:?Mesa 26.1 or newer source tree required}")
loader=$(realpath "${2:?aarch64 Vulkan loader library required}")
headers=$(realpath "${3:?Vulkan SDK include directory required}")
output=$(realpath -m "${4:?build and output directory required}")
jobs=${5:-2}
[[ $(uname -s) == Linux && $(uname -m) == aarch64 && "$jobs" =~ ^[1-9][0-9]*$ ]]
test -r "$headers/vulkan/vulkan.h"

mkdir -p "$output"
wayland_patch="$platform/mesa-wayland-kopper-no-render-node.patch"
if ! patch --dry-run --silent --reverse --directory="$source_dir" -p1 < "$wayland_patch"; then
    patch --silent --forward --directory="$source_dir" -p1 < "$wayland_patch"
fi
setup=(meson setup)
if [[ -f "$output/build/build.ninja" ]]; then setup+=(--reconfigure); fi
"${setup[@]}" "$output/build" "$source_dir" --prefix=/marble-gpu --libdir=lib \
    --buildtype=release -Db_ndebug=true -Dplatforms=wayland \
    -Dgallium-drivers=softpipe,zink -Dvulkan-drivers=freedreno -Dfreedreno-kmds=msm,kgsl \
    -Dllvm=disabled -Dglx=disabled -Degl=enabled -Dgles1=disabled -Dgles2=enabled \
    -Dgbm=enabled -Dglvnd=disabled -Dbuild-tests=false
meson compile -C "$output/build" -j "$jobs"
DESTDIR="$output/root" meson install -C "$output/build" --no-rebuild

prefix="$output/root/marble-gpu"
test -s "$prefix/lib/libvulkan_freedreno.so"
grep -Fq /dev/kgsl-3d0 <(strings "$prefix/lib/libvulkan_freedreno.so")
install -D -m 0755 "$loader" "$prefix/lib/libvulkan.so.1"
mkdir -p "$prefix/bin"
cc -std=c11 -O2 -Wall -Wextra -Werror -I"$headers" "$platform/egl/vulkan-submit-probe.c" \
    -L"$prefix/lib" -Wl,-rpath,'$ORIGIN/../lib' -l:libvulkan.so.1 -o "$prefix/bin/vulkan-submit-probe"
read -r -a png_flags <<< "$(pkg-config --cflags --libs libpng)"
cc -std=c11 -O2 -Wall -Wextra -Werror "$platform/egl/check-visible-png.c" \
    "${png_flags[@]}" -o "$prefix/bin/check-visible-png"

icd_dir="$prefix/share/vulkan/icd.d"
icds=("$icd_dir"/freedreno_icd.*.json)
[[ ${#icds[@]} == 1 && -s "${icds[0]}" ]]
install -m 0644 "${icds[0]}" "$icd_dir/marble-freedreno.json"
install -D -m 0644 "$wayland_patch" "$prefix/share/marble/mesa-wayland-kopper-no-render-node.patch"
LD_LIBRARY_PATH="$prefix/lib" ldd "$prefix/lib/libvulkan_freedreno.so" \
    "$prefix/lib/libEGL.so.1" "$prefix/bin/vulkan-submit-probe" > "$output/needed-libraries.log"
! grep -Fq 'not found' "$output/needed-libraries.log"
tar --exclude='._*' --exclude='.DS_Store' --owner=0 --group=0 -czf "$output/native-gpu.tar.gz" -C "$output/root" marble-gpu
(cd "$output" && sha256sum native-gpu.tar.gz > gpu.SHA256SUMS)
