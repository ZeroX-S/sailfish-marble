#!/usr/bin/env bash
# Run as root in marble-hadk. The source, kernel and sysroot inputs are read-only.
set -euo pipefail
base=/var/lib/marble-hadk
build=$base/build-p10-haptics-fix
release=5.10.245-gki-g992742f9cdcc
reference=$base/build-camera-suspend
kernel=$base/android-source/kernel/xiaomi/sm8450
matched=$base/marble-core-pidns
src=$(cd "$(dirname "$0")" && pwd -P)
[[ $(uname -m) == aarch64 && $(id -u) == 0 ]]
[[ $(cat "$matched/include/config/kernel.release") == "$release" ]]
[[ $(cat "$reference/kernel-output/include/config/kernel.release") == "$release" ]]
mkdir -p "$build"
scratch=$(mktemp -d "$build/kernel.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
mkdir "$scratch"/{module,llvm}
mkdir -p "$build/out"
cp -a --reflink=auto "$reference/kernel-output" "$scratch/kbuild"
cp -a --reflink=auto "$reference/x86root" "$scratch/x86root"
install -m 644 "$kernel/drivers/input/misc/qcom-hv-haptics.c" "$scratch/module/"
(
    cd "$scratch/module"
    printf '%s  qcom-hv-haptics.c\n' 324c38fbca54fd1e1c5b6f1db645e929e599cd66b8f0d5d79b666a402968c0b4 | sha256sum -c
    patch --batch --fuzz=0 -p4 < "$src/qcom-hv-haptics-marble.patch"
    cat > Kbuild <<'KBUILD'
obj-m := qcom-hv-haptics.o
CFLAGS_qcom-hv-haptics.o += -DCONFIG_TARGET_PRODUCT_MARBLE
KBUILD
)
# Build the alternate uinput module only when explicitly running the HVF gate.
if [[ ${1:-} == --fixture ]]; then
    install -m 644 "$kernel/drivers/input/misc/uinput.c" "$scratch/module/uinput-marble-test.c"
    install -m 644 "$kernel/drivers/input/input-compat.h" "$scratch/module/"
    patch --batch --fuzz=0 -d "$scratch/module" -p1 \
        < "$src/ngfd-marble-fifo/verify/uinput-marble-test.patch"
    printf 'obj-m += uinput-marble-test.o\n' >> "$scratch/module/Kbuild"
fi
install -m 644 "$reference/effective.symvers" "$scratch/kbuild/Module.symvers"
for wrapper in "$reference/toolroot/usr/bin"/clang* "$reference/toolroot/usr/bin/ld.lld" "$reference/toolroot/usr/bin"/llvm-*; do
    [[ -f $wrapper ]] || continue
    sed -e "s|$reference/x86root|$scratch/x86root|g" \
        -e '/^case .* in/a\    "$HAPTICS_SCRATCH"/*) root_cwd="$host_cwd" ;;' \
        "$wrapper" > "$scratch/llvm/${wrapper##*/}"
    chmod 755 "$scratch/llvm/${wrapper##*/}"
done
unshare --mount --propagation private bash -eu -s -- "$base" "$reference" "$scratch" "$kernel" <<'BUILD' > "$build/out/kernel-build.log" 2>&1
base=$1 reference=$2 scratch=$3 kernel=$4
x86=$scratch/x86root
mount -t proc proc "$x86/proc"
for dir in "$base/android-source" "$base/marble-core-pidns" "$scratch/kbuild" "$scratch/module"; do
    mkdir -p "$x86$dir"
    mount --bind "$dir" "$x86$dir"
    case "$dir" in "$base/android-source"|"$base/marble-core-pidns") mount -o remount,bind,ro "$x86$dir" ;; esac
done
export PATH="$scratch/llvm:$reference/toolroot/usr/bin:$scratch/kbuild/host-tools:$PATH"
export HAPTICS_SCRATCH="$scratch"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0="$kernel"
unset KBUILD_MODPOST_WARN KBUILD_MODPOST_NOFINAL
clang --version
make -j2 -C "$kernel" O="$scratch/kbuild" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
    HOSTCC=gcc HOSTCXX=g++ M="$scratch/module" modules
BUILD
install -m 644 "$scratch/module/qcom-hv-haptics.ko" "$build/out/"
if [[ ${1:-} == --fixture ]]; then
    install -m 644 "$scratch/module/uinput-marble-test.ko" "$build/out/"
fi
