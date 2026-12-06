#!/bin/bash
set -euo pipefail
base=/var/lib/marble-hadk
build=$base/build-p10-audio-wired
camera=$base/build-camera-suspend
src=$(cd -- "$(dirname -- "$0")" && pwd)
kwork=$(mktemp -d "$build/kernel-test.XXXXXXXX")
trap 'rm -rf -- "$kwork"' EXIT
kernel=$(realpath "$camera/kernel-output/source")
mkdir -p "$kwork/llvm" "$kwork/card"
cp -a --reflink=auto "$camera/kernel-output" "$kwork/kbuild"
cp -a --reflink=auto "$camera/x86root" "$kwork/x86root"
cp "$camera/effective.symvers" "$kwork/kbuild/Module.symvers"
cp "$src/card-fixture.c" "$kwork/card/"
printf 'obj-m := card-fixture.o\n' > "$kwork/card/Kbuild"

for tool in "$camera/toolroot/usr/bin"/clang* "$camera/toolroot/usr/bin/ld.lld" "$camera/toolroot/usr/bin"/llvm-*; do
    [ -f "$tool" ] || continue
    sed -e "s|$camera/x86root|$kwork/x86root|g" \
        -e '/^case .* in/a\    "$MARBLE_JACK_FIXTURE_BUILD"/*) root_cwd="$host_cwd" ;;' \
        "$tool" > "$kwork/llvm/${tool##*/}"
    chmod +x "$kwork/llvm/${tool##*/}"
done

unshare --mount --propagation private bash -e -s -- "$base" "$camera" "$kwork" "$kernel" <<'BUILD'
base=$1 camera=$2 work=$3 kernel=$4
mount -t proc proc "$work/x86root/proc"
for dir in "$base/android-source" "$base/marble-core-pidns" "$work/kbuild" "$work/card"; do
    mkdir -p "$work/x86root$dir"
    mount --bind "$dir" "$work/x86root$dir"
    case "$dir" in "$base/and"*|"$base/marble-core-pidns")
        mount -o remount,bind,ro "$work/x86root$dir" ;;
    esac
done
export PATH="$work/llvm:$camera/toolroot/usr/bin:$work/kbuild/host-tools:$PATH"
export MARBLE_JACK_FIXTURE_BUILD="$work"
make -j4 -C "$kernel" O="$work/kbuild" M="$work/card" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    HOSTCC=gcc HOSTCXX=g++ modules
BUILD
cp "$kwork/card/card-fixture.ko" "$build/"
