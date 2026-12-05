#!/bin/sh
# Run as root in marble-hadk. All writes are in a fresh VPU20 build directory.
set -eu
[ "$#" -eq 1 ] || { echo "usage: $0 NEW_VM_BUILD_DIR" >&2; exit 2; }
base=/var/lib/marble-hadk
camera=$base/build-camera-suspend
output=$camera/kernel-output
symvers=$camera/effective.symvers
kernel=$(realpath "$output/source")
video=$kernel-modules/qcom/opensource/video-driver
providers=$base/build-droidmedia-v1/fixture-providers
release=5.10.245-gki-g992742f9cdcc
src=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
build=$(realpath -m "$1")
case "$build" in "$base"/build-vpu20-diag-v1/run-*) ;; *) exit 2 ;; esac
[ "$(id -u)" = 0 ]
[ "$(cat "$output/include/config/kernel.release")" = "$release" ]
mkdir "$build"
mkdir "$build/llvm" "$build/clock" "$build/out"
cp -a --reflink=auto "$output" "$build/kbuild"
cp -a --reflink=auto "$camera/x86root" "$build/x86root"
cp -a --reflink=auto "$video" "$build/video"
rm "$build/kbuild/Module.symvers"
cp "$symvers" "$build/kbuild/Module.symvers"
cp "$kernel/drivers/clk/qcom/"*.h "$kernel/drivers/clk/qcom/videocc-waipio.c" "$build/clock/"
patch -d "$build/clock" -p1 < "$src/videocc-pm.patch"
patch -d "$build/video" -p1 < "$src/vidc-trace.patch"
printf 'obj-m := videocc-waipio.o\n' > "$build/clock/Kbuild"
if [ -f "$src/qemu-clock-fixture.c" ]; then
    cp "$src/qemu-clock-fixture.c" "$build/clock/"
    printf 'obj-m += qemu-clock-fixture.o\n' >> "$build/clock/Kbuild"
fi
reference=$providers/extra/marble/camera.ko
sha256sum "$symvers" "$output/.config" "$output/arch/arm64/boot/Image" "$reference" > "$build/inputs.sha256"
for tool in "$camera/toolroot/usr/bin"/clang* "$camera/toolroot/usr/bin/ld.lld" "$camera/toolroot/usr/bin"/llvm-*; do
    [ -f "$tool" ] || continue
    # shellcheck disable=SC2016
    sed -e "s|$camera/x86root|$build/x86root|g" \
        -e '/^case .* in/a\    "$MARBLE_VPU_BUILD_DIR"/*) root_cwd="$host_cwd" ;;' \
        "$tool" > "$build/llvm/${tool##*/}"
    chmod +x "$build/llvm/${tool##*/}"
done

unshare --mount --propagation private sh -eu -s -- "$base" "$camera" "$build" "$kernel" <<'BUILD'
base=$1 camera=$2 build=$3 kernel=$4
x86=$build/x86root
mount -t proc proc "$x86/proc"
for dir in "$base/android-source" "$base/marble-core-pidns" "$build/kbuild" "$build/video" "$build/clock"; do
    mkdir -p "$x86$dir"
    mount --bind "$dir" "$x86$dir"
done
export PATH="$build/llvm:$camera/toolroot/usr/bin:$build/kbuild/host-tools:$PATH"
export MARBLE_VPU_BUILD_DIR="$build"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0="$kernel"
unset KBUILD_MODPOST_WARN KBUILD_MODPOST_NOFINAL
clang --version > "$build/compiler.txt"
kmake() {
    make -j4 -C "$kernel" O="$build/kbuild" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
        HOSTCC=gcc HOSTCXX=g++ "$@" modules
}
kmake M="$build/clock" > "$build/clock-build.log" 2>&1
kmake M="$build/video" VIDEO_ROOT="$build/video" > "$build/video-build.log" 2>&1
BUILD

python3 "$src/verify-modules.py" "$symvers" "$providers" "$reference" "$release" \
    "$build/clock/videocc-waipio.ko" "$build/video/msm_video.ko" > "$build/crc-verification.tsv"
cp "$build/clock/videocc-waipio.ko" "$build/video/msm_video.ko" "$build/out/"
gcc -static -O2 -Wall -Wextra -Werror "$src/stream-sync.c" -o "$build/out/stream-sync"
