#!/bin/sh
# Build in Lima using the Camera Suspend output and the existing LLVM chroot.
set -eu
[ "$#" -eq 1 ] || { echo "usage: sudo $0 NEW_OUTPUT_DIRECTORY" >&2; exit 2; }
[ "$(id -u)" -eq 0 ]
build=$(realpath -m "$1")
base=/var/lib/marble-hadk
camera=$base/build-camera-suspend
out=$camera/kernel-output
kernel=$(realpath "$out/source")
release=5.10.245-gki-g992742f9cdcc
scripts=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
verifier=$scripts/verify-modules.py
[ -f "$verifier" ] || verifier=$scripts/../media/droidmedia/kernel/verify-modules.py
[ "$(cat "$out/include/config/kernel.release")" = "$release" ]
grep -Fx 'CONFIG_IR_SPI=m' "$out/.config"
grep -Fx 'CONFIG_RC_CORE=y' "$out/.config"
grep -Fx 'CONFIG_LIRC=y' "$out/.config"
mkdir "$build"
cp -a --reflink=auto "$out" "$build/kbuild"
cp -a --reflink=auto "$camera/x86root" "$build/x86root"
mkdir "$build/llvm" "$build/ir"
rm -f "$build/kbuild/Module.symvers"
cp "$camera/effective.symvers" "$build/kbuild/Module.symvers"
cp "$kernel/drivers/media/rc/ir-spi.c" "$build/ir/"
printf 'obj-m += ir-spi.o\n' > "$build/ir/Kbuild"
for tool in "$camera/toolroot/usr/bin"/clang* "$camera/toolroot/usr/bin/ld.lld" "$camera/toolroot/usr/bin"/llvm-*; do
    [ -f "$tool" ] || continue
    sed -e "s|$camera/x86root|$build/x86root|g" \
        -e '/^case .* in/a\    "$MARBLE_IR_BUILD_DIR"/*) root_cwd="$host_cwd" ;;' \
        "$tool" > "$build/llvm/${tool##*/}"
    chmod 0755 "$build/llvm/${tool##*/}"
done
unshare --mount --propagation private sh -eu -s -- "$build" "$camera" "$kernel" "$base" <<'BUILD'
build=$1 camera=$2 kernel=$3 base=$4
x86=$build/x86root
mount -t proc proc "$x86/proc"
for dir in "$base/android-source" "$base/marble-core-pidns" "$build/kbuild" "$build/ir"; do
    mkdir -p "$x86$dir"
    mount --bind "$dir" "$x86$dir"
done
export PATH="$build/llvm:$camera/toolroot/usr/bin:$build/kbuild/host-tools:$PATH"
export MARBLE_IR_BUILD_DIR="$build"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0="$kernel"
unset KBUILD_MODPOST_WARN KBUILD_MODPOST_NOFINAL
clang --version
make -j4 -C "$kernel" O="$build/kbuild" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    HOSTCC=gcc HOSTCXX=g++ M="$build/ir" modules
BUILD
providers=$camera/verify-root/lib/modules/$release
reference=$providers/extra/marble/camera.ko
python3 "$verifier" "$camera/effective.symvers" "$providers" "$reference" "$release" \
    "$build/ir/ir-spi.ko" > "$build/ir-verification.txt"
modinfo "$build/ir/ir-spi.ko" >> "$build/ir-verification.txt"
sha256sum "$camera/effective.symvers" "$out/.config" "$build/ir/ir-spi.c" \
    "$build/ir/ir-spi.ko" >> "$build/ir-verification.txt"
