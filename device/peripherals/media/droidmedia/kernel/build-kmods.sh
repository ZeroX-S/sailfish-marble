#!/bin/sh
# Run as root in marble-hadk with an isolated staging directory.
set -eu

usage() {
    echo "usage: sudo $0 {target|fixture} KERNEL_OUTPUT EFFECTIVE_SYMVERS PROVIDER_DIR NEW_BUILD_DIR" >&2
    exit 2
}
fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

[ "$#" -eq 5 ] || usage
case $1 in
    target|fixture) release=5.10.245-gki-g992742f9cdcc ;;
    *) usage ;;
esac
mode=$1
kernel_output=$(realpath "$2")
symvers=$(realpath "$3")
providers=$(realpath "$4")
build=$(realpath -m "$5")
scripts=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
base=/var/lib/marble-hadk
camera_build=$base/build-camera-suspend
work=$base/build-droidmedia-v1
case $mode:$build in
    "$mode:$work"/"$mode"-*) ;;
    *) fail "expected a new $mode-* directory under $work" ;;
esac

[ "$(id -u)" -eq 0 ] || fail "root required for the private LLVM mount namespace"
actual=$(cat "$kernel_output/include/config/kernel.release")
[ "$actual" = "$release" ] || fail "kernel output release is $actual, expected $release"
grep -Fx "#define UTS_RELEASE \"$release\"" "$kernel_output/include/generated/utsrelease.h"
[ -s "$symvers" ] || fail "missing effective.symvers"
kernel=$(realpath "$kernel_output/source")
video=$base/android-source/kernel/xiaomi/sm8450-modules/qcom/opensource/video-driver
clock=$base/marble-core-v1/drivers/clk/qcom/videocc-waipio.ko
[ -f "$video/Kbuild" ] || fail "missing Qualcomm video source"
[ -d "$providers" ] || fail "missing module provider tree"
reference=$(find "$providers" -name camera.ko -type f)
[ -f "$reference" ] || fail "expected one provider tree camera.ko as the target vermagic reference"

mkdir "$build"
mkdir "$build/out" "$build/llvm" "$build/clock"
cp -a --reflink=auto "$kernel_output" "$build/kbuild"
cp -a --reflink=auto "$camera_build/x86root" "$build/x86root"
cp -a --reflink=auto "$video" "$build/video"
rm -f "$build/kbuild/Module.symvers"
cp "$symvers" "$build/kbuild/Module.symvers"
sha256sum "$symvers" "$kernel_output/.config" "$reference" > "$build/inputs.sha256"

# Extend the Camera Suspend compiler wrappers to recognize this task's build path.
for tool in "$camera_build/toolroot/usr/bin"/clang* "$camera_build/toolroot/usr/bin"/ld.lld \
            "$camera_build/toolroot/usr/bin"/llvm-*; do
    [ -f "$tool" ] || continue
    name=${tool##*/}
    sed -e "s|$camera_build/x86root|$build/x86root|g" \
        -e '/^case .* in/a\    "$MARBLE_VIDEO_BUILD_DIR"/*) root_cwd="$host_cwd" ;;' \
        "$tool" > "$build/llvm/$name"
    chmod +x "$build/llvm/$name"
done

unshare --mount --propagation private sh -eu -s -- "$build" "$camera_build" "$kernel" "$base" "$clock" "$scripts" "$symvers" "$providers" "$reference" "$release" <<'BUILD'
build=$1 camera_build=$2 kernel=$3 base=$4 clock=$5 scripts=$6 symvers=$7 providers=$8 reference=$9
shift 9
release=$1
x86=$build/x86root
mount -t proc proc "$x86/proc"
for dir in "$base/android-source" "$base/marble-core-pidns" "$kernel"; do
    case $dir in "$base/android-source/"*) continue ;; esac
    mkdir -p "$x86$dir"
    mount --bind "$dir" "$x86$dir"
done
# Map only the build inputs and targets; x86root itself lives below the work directory.
for name in kbuild video clock; do
    mkdir -p "$x86$build/$name"
    mount --bind "$build/$name" "$x86$build/$name"
done

export PATH="$build/llvm:$camera_build/toolroot/usr/bin:$build/kbuild/host-tools:$PATH"
export MARBLE_VIDEO_BUILD_DIR="$build"
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=safe.directory
export GIT_CONFIG_VALUE_0="$kernel"
unset KBUILD_MODPOST_WARN KBUILD_MODPOST_NOFINAL

kmake() {
    make -j4 -C "$kernel" O="$build/kbuild" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
        HOSTCC=gcc HOSTCXX=g++ "$@"
}
clang --version > "$build/compiler.txt"

if python3 "$scripts/verify-modules.py" "$symvers" "$providers" "$reference" "$release" "$clock" > "$build/original-videocc.log" 2>&1; then
    cp "$clock" "$build/clock/videocc-waipio.ko"
else
    cp "$kernel/drivers/clk/qcom/"*.h "$build/clock/"
    cp "$kernel/drivers/clk/qcom/videocc-waipio.c" "$build/clock/"
    printf 'obj-m += videocc-waipio.o\n' > "$build/clock/Kbuild"
    kmake M="$build/clock" modules > "$build/clock-build.log" 2>&1
fi
kmake M="$build/video" VIDEO_ROOT="$build/video" modules > "$build/video-build.log" 2>&1
python3 "$scripts/verify-modules.py" "$symvers" "$providers" "$reference" "$release" \
    "$build/clock/videocc-waipio.ko" "$build/video/msm_video.ko" > "$build/verification.txt"
cp "$build/clock/videocc-waipio.ko" "$build/video/msm_video.ko" "$build/out/"
(cd "$build/out" && sha256sum ./*.ko > SHA256SUMS)
BUILD
