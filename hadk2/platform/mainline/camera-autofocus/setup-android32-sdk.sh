#!/bin/bash
# SPDX-License-Identifier: LGPL-2.1-or-later
# Regenerate paths and libyuv after extracting the recorded private SDK inputs.
set -euo pipefail
base=$(realpath -e -- "${1:?extracted private Android32 SDK directory}")
cd "$base"
sys=$base/ndk-selective/android-ndk-r27d/toolchains/llvm/prebuilt/linux-x86_64/sysroot
lib=$sys/usr/lib/aarch64-linux-android/32
res=$base/clang-resource
[ "$(uname -sm)" = 'Linux aarch64' ]
[ -f "$sys/usr/include/vndk/hardware_buffer.h" ]
[ -f "$res/lib/linux/libclang_rt.builtins-aarch64-android.a" ]
[ -f "$lib/libc++_shared.so" ]
[ -f "$base/yuv/include/libyuv.h" ]
[ ! -e "$res/include" ]
[ ! -d yuv-objects ]
mkdir -p android-pc
ln -s "$(clang-19 --print-resource-dir)/include" "$res/include"
for dep in libexif libjpeg libhardware; do
 [ -d "$base/platform-headers/$dep" ]
 printf 'Name: %s\nDescription: Android platform %s\nVersion: 32.0\nCflags: -I%s/platform-headers/%s\nLibs: -L%s -l%s\n' "$dep" "$dep" "$base" "$dep" "$lib" "${dep#lib}" > "android-pc/$dep.pc"
done
cat > android32.ini <<EOF
[binaries]
c = ['clang-19', '--target=aarch64-linux-android32', '--sysroot=$sys', '-resource-dir', '$res', '-mno-outline-atomics']
cpp = ['clang++-19', '--target=aarch64-linux-android32', '--sysroot=$sys', '-resource-dir', '$res', '-mno-outline-atomics']
ar = 'llvm-ar-19'
strip = 'llvm-strip-19'
pkg-config = 'pkg-config'
[properties]
needs_exe_wrapper = true
pkg_config_libdir = '$base/android-pc'
[built-in options]
c_link_args = ['--rtlib=compiler-rt', '--unwindlib=none', '--ld-path=/usr/bin/ld.lld-19', '-Wl,-rpath-link,$lib']
cpp_link_args = ['--rtlib=compiler-rt', '--unwindlib=none', '--ld-path=/usr/bin/ld.lld-19', '-Wl,-rpath-link,$lib']
[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'
EOF
mkdir yuv-objects
printf '%s\n' "$base"/yuv/source/*.cc | xargs -P4 -I@ bash -c '
 f=$1; base=$2; sys=$3; res=$4
 clang++-19 --target=aarch64-linux-android32 --sysroot="$sys" -resource-dir "$res" -mno-outline-atomics -DLIBYUV_DISABLE_SME -O2 -fPIC -I"$base/yuv/include" -c "$f" -o "$base/yuv-objects/${f##*/}.o"
' bash @ "$base" "$sys" "$res" >yuv-build.log 2>&1 || { tail -35 yuv-build.log; exit 1; }
llvm-ar-19 rcs yuv-objects/libyuv.a yuv-objects/*.o
printf 'Name: libyuv\nDescription: Android static libyuv\nVersion: 1\nCflags: -I%s/yuv/include\nLibs: %s/yuv-objects/libyuv.a\n' "$base" "$base" > android-pc/libyuv.pc
printf 'android32_sdk=ready|ndk=r27d|clang=19|target=api32|yuv=neon-no-sme\n'
