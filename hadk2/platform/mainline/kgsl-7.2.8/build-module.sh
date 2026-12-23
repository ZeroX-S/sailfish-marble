#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

if [[ $# -lt 4 || $# -gt 5 ]]; then
    printf 'Usage: %s KGSL_CHECKOUT LINUX_SOURCE LINUX_BUILD NEW_OUTPUT_DIR [JOBS]\n' "$0" >&2
    exit 2
fi

checkout=$(realpath "$1")
source=$(realpath "$2")
build=$(realpath "$3")
output_parent=$(cd -- "$(dirname -- "$4")" && pwd -P)
output=$output_parent/$(basename -- "$4")
jobs=${5:-$(getconf _NPROCESSORS_ONLN)}
llvm=${LLVM:-1}
revision=9ae39989ab1fe8e2bbcbd5245a0dc1e353e72473
here=$(cd -- "$(dirname -- "$0")" && pwd -P)

[[ $(uname -s) == Linux && $jobs =~ ^[1-9][0-9]*$ && $llvm =~ ^(1|-[0-9]+)$ ]]
[[ ! -e $output && ! -L $output ]]
[[ $(cat "$build/include/config/kernel.release") == 7.2.8 && -s $build/Module.symvers ]]
grep -Fxq 'CONFIG_MODULES=y' "$build/.config"
grep -Fxq 'CONFIG_ARM64=y' "$build/.config"
git -C "$checkout" cat-file -e "$revision^{commit}"
work=$(mktemp -d "$output_parent/.marble-kgsl.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir -- "$work/module" "$work/bundle"
git -C "$checkout" archive "$revision" | tar -xf - -C "$work/module"
patches=("$here"/0*.patch)
for patch in "${patches[@]}"; do
    GIT_CEILING_DIRECTORIES="$work" git -C "$work/module" apply --check "$patch"
    GIT_CEILING_DIRECTORIES="$work" git -C "$work/module" apply "$patch"
done
unset LDFLAGS
make --no-print-directory -C "$source" O="$build" M="$work/module" ARCH=arm64 \
    LLVM="$llvm" KERNEL_SRC="$source" CONFIG_QCOM_KGSL=m -j "$jobs" modules
llvm-strip"${llvm#1}" -g -o "$work/bundle/msm_kgsl.ko" "$work/module/msm_kgsl.ko"
vermagic=$(modinfo -F vermagic "$work/bundle/msm_kgsl.ko")
[[ $vermagic == '7.2.8 '* && $vermagic == *' aarch64' ]]
{
    printf 'kgsl_revision=%s\nvermagic=%s\n' "$revision" "$vermagic"
    printf 'kernel_config_sha256=%s\n' "$(sha256sum "$build/.config" | cut -d ' ' -f 1)"
    printf 'kernel_symvers_sha256=%s\n' "$(sha256sum "$build/Module.symvers" | cut -d ' ' -f 1)"
} > "$work/bundle/SOURCE"
(cd "$here"; sha256sum -- 0*.patch) > "$work/bundle/patches.sha256"
(cd "$work/bundle"; sha256sum msm_kgsl.ko SOURCE patches.sha256 > SHA256SUMS)
mv -T -- "$work/bundle" "$output"
printf 'marble_kgsl_module=ready|kernel=7.2.8|output=%s\n' "$output"
