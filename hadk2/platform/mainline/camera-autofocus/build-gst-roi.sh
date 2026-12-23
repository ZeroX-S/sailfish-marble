#!/bin/bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Build in native AArch64 Linux against a prepared Sailfish 5.3.0.26 sysroot.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
sdk=$(realpath -e -- "${1:?prepared Sailfish sysroot including droidmedia development files}")
archive=$(realpath -e -- "${2:?pinned gst-droid source archive}")
out=$(realpath -m -- "${3:?output directory}")
[ "$(uname -sm)" = 'Linux aarch64' ]
printf '%s  %s\n' 92d1f989341a30347be7d60f58ef351e8b75745ecf100208911df210b80c0c29 "$archive" | sha256sum -c --strict
patches=(
 "$here/../camera-libcamera/gst-droid-20261102-preview-avc.patch"
 "$here/gst-baseline/wave11b-gst-droid-zoom-ratios.patch"
 "$here/gst-baseline/wave11c-gst-droid-camera1-rounding.patch"
 "$here/gst-baseline/wave11c-gst-droid-zoom-logging.patch"
 "$here/gst-droid-empty-roi.patch"
)
digests=(
 f3180a8a0b75da02a29b3fe9d5f0a3761bb589ca80ff27a89e73eecc04058964
 ed3f2b9671bbf92f7e7e727bd5764dfb80ce5bad06b25aa253b09cc39522f936
 bc42302990e43db2289453ad58d4e84c4056bb0d95f1823f4498cd08f01f361a
 4fc8e5876e96e880e29265cf168009b605622a3a3694e995c800ea42d37c7c8f
 56919afd56b1ff4ff5cd52d78c10166e332477ae558fa2d6e4d9e1d01631c83c
)
for i in "${!patches[@]}"; do printf '%s  %s\n' "${digests[$i]}" "${patches[$i]}" | sha256sum -c --strict; done
export PKG_CONFIG_SYSROOT_DIR=$sdk
export PKG_CONFIG_LIBDIR=$sdk/usr/lib64/pkgconfig
[ "$(pkg-config --modversion gstreamer-1.0)" = 1.28.6 ]
[ "$(pkg-config --modversion droidmedia)" = 0.20260902.0 ]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
tar --no-same-owner -xzf "$archive" -C "$work"
source=$work/gst-droid-7335ebcaff1f7a0207f30c3057b3ef8afad675a8
for patchfile in "${patches[@]}"; do patch --batch --forward -p1 -d "$source" < "$patchfile"; done
python3 - "$sdk" "$work/sailfish.ini" <<'PY'
import pathlib, sys
sdk, output = sys.argv[1:]
assert "'" not in sdk and '\n' not in sdk
pathlib.Path(output).write_text(f"""[binaries]
c = ['gcc', '--sysroot={sdk}', '-B{sdk}/usr/lib64']
cpp = ['g++', '--sysroot={sdk}', '-B{sdk}/usr/lib64']
ar = 'ar'
strip = 'strip'
pkg-config = 'pkg-config'
[properties]
needs_exe_wrapper = true
sys_root = '{sdk}'
pkg_config_libdir = '{sdk}/usr/lib64/pkgconfig'
[built-in options]
c_link_args = ['-L{sdk}/usr/lib64', '-Wl,-rpath-link,{sdk}/usr/lib64']
cpp_link_args = ['-L{sdk}/usr/lib64', '-Wl,-rpath-link,{sdk}/usr/lib64']
[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'
""")
PY
mkdir -p -- "$out"
meson setup "$work/build" "$source" --cross-file "$work/sailfish.ini" -Dbuildtype=release -Dwerror=true > "$out/configure.log" 2>&1 || { tail -35 "$out/configure.log"; exit 1; }
ninja -C "$work/build" -j4 gst/libgstdroid.so > "$out/build.log" 2>&1 || { tail -45 "$out/build.log"; exit 1; }
readelf -h "$work/build/gst/libgstdroid.so" | grep -Eq 'Machine:[[:space:]]+AArch64'
install -m755 "$work/build/gst/libgstdroid.so" "$out/libgstdroid.so"
printf 'gst_droid_commit=7335ebcaff1f7a0207f30c3057b3ef8afad675a8\ngstreamer=1.28.6\ndroidmedia_headers=0.20260902.0\n' > "$out/SOURCE"
sha256sum "${patches[@]}" >> "$out/SOURCE"
sha256sum "$out/libgstdroid.so"
printf 'gst_roi_build=ready|architecture=aarch64|werror=yes|patches=5\n'
