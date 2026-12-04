#!/bin/sh
# Build only in the disposable Lima tree. No fixture enters the install pack.
set -eu
cd /var/lib/marble-hadk/build-fingerprint-v3
export TMPDIR=$PWD/tmp
a=../android-source
llvm=$a/prebuilts/clang/host/linux-x86/clang-r536225
hostlibs=../build-camera-suspend/x86root/usr/lib/x86_64-linux-gnu
inc=$a/prebuilts/vndk/v30/arm64/include
lib=../build-modem-gnss-v2/ota/vendor/lib64
out=tmp/hidl
mkdir -p "$out"
"$a/prebuilts/build-tools/linux_musl-arm64/bin/hidl-gen" -o "$out" -Lc++-impl \
    -randroid.hardware:"$a/hardware/interfaces" -randroid.hidl:"$a/system/libhidl/transport" android.hardware.gatekeeper@1.0
# Select hidl-gen's supplied passthrough factory. Leave all credential methods as generated.
sed -e 's@^//IGatekeeper\*@V1_0::IGatekeeper*@' -e 's@    //return new Gatekeeper();@    return new Gatekeeper();@' \
    -e 's@^//}@}@' "$out/Gatekeeper.cpp" >"$out/generated.cpp"
sed 's@^// extern "C" IGatekeeper\*@extern "C" V1_0::IGatekeeper*@' "$out/Gatekeeper.h" >"$out/generated.h"
mv "$out/generated.h" "$out/Gatekeeper.h"
mv "$out/generated.cpp" "$out/Gatekeeper.cpp"
set -- -std=c++17 -fPIC -fno-exceptions -fno-rtti -Wno-deprecated -target aarch64-linux-android35 -nostdinc++ --sysroot=/nonexistent \
    -isystem "$llvm/android_libc++/platform/aarch64/include/c++/v1" -isystem "$llvm/include/c++/v1" \
    -isystem "$a/bionic/libc/include" -isystem "$a/bionic/libc/kernel/uapi/asm-arm64" \
    -isystem "$a/bionic/libc/kernel/uapi" -isystem "$a/bionic/libc/kernel/android/uapi"
find "$inc/system" "$inc/frameworks" "$inc/hardware" -type d -name include >"$out/include-paths"
while IFS= read -r path; do set -- "$@" -I"$path"; done <"$out/include-paths"
for path in "$inc"/generated-headers/hardware/interfaces/gatekeeper/1.0/*/gen \
    "$inc"/generated-headers/system/libhidl/transport/base/1.0/*/gen \
    "$inc"/generated-headers/system/libhidl/transport/manager/1.0/*/gen; do set -- "$@" -I"$path"; done
"$hostlibs/ld-linux-x86-64.so.2" --library-path "$hostlibs:$llvm/lib" "$llvm/bin/clang-19" \
    -resource-dir "$llvm/lib/clang/19" -I"$inc/system/core/liblog/include_vndk" "$@" -c "$out/Gatekeeper.cpp" -o "$out/stub.o"
ld -shared -soname android.hardware.gatekeeper@1.0-impl-qti.so "$out/stub.o" "$lib/android.hardware.gatekeeper@1.0.so" \
    "$lib/libhidlbase.so" "$lib/libutils.so" "$lib/libc++.so" -o "$out/registration-only.so"
sha256sum "$out/registration-only.so"
