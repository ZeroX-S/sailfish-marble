#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

revision=c8dafb0aedb685b61387c879c246fc46bc49b98c
recipe_path=device/testing/linux-xiaomi-marble
archive_name=linux-7.2.8.tar.xz
dtb_name=sm8475-xiaomi-marble.dtb

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

usage() {
    printf 'Usage: %s {dtb|build|halium-config|halium-build|halium-camera-config|halium-camera-build|halium-sde-config|halium-sde-build|halium-sde-bt-config|halium-sde-bt-camera-config} PMAPORTS_CHECKOUT LINUX_TARBALL NEW_OUTPUT_DIR [JOBS]\n' "$0"
    printf '       %s {halium-sde-kgsl-build|halium-sde-kgsl-bt-build|halium-sde-kgsl-bt-camera-build} PMAPORTS_CHECKOUT LINUX_TARBALL NEW_OUTPUT_DIR JOBS KGSL_CHECKOUT\n' "$0"
    printf '       %s halium-sde-kgsl-bt-camera-tipc-build PMAPORTS_CHECKOUT LINUX_TARBALL NEW_OUTPUT_DIR JOBS KGSL_CHECKOUT\n' "$0"
}

if [[ ${1:-} == --help || ${1:-} == -h ]]; then
    usage
    exit 0
fi
[[ $# -ge 4 ]] || { usage >&2; exit 2; }
mode=$1
kgsl_checkout=
bluetooth_stack=
camera_stack=
tipc_fragment=
case "$mode" in
    dtb|build|halium-config|halium-build|halium-camera-config|halium-camera-build|halium-sde-config|halium-sde-build|halium-sde-bt-config|halium-sde-bt-camera-config)
        [[ $# -le 5 ]] || { usage >&2; exit 2; }
        ;;
    halium-sde-kgsl-build|halium-sde-kgsl-bt-build|halium-sde-kgsl-bt-camera-build|halium-sde-kgsl-bt-camera-tipc-build)
        [[ $# -eq 6 ]] || { usage >&2; exit 2; }
        kgsl_checkout=$(realpath "$6")
        [[ -d $kgsl_checkout ]] || fail 'Missing KGSL checkout.'
        ;;
    *) usage >&2; exit 2 ;;
esac
jobs=${5:-$(getconf _NPROCESSORS_ONLN)}
[[ $jobs =~ ^[1-9][0-9]*$ ]] || fail 'JOBS must be a positive integer'

commands=(git tar xz clang python3 sha512sum sha256sum)
if [[ $mode == dtb ]]; then
    commands+=(dtc fdtget)
else
    [[ $(uname -s) == Linux ]] || fail 'Kbuild requires a Linux host; use dtb for a standalone device-tree build.'
    commands+=(make bison flex ld.lld)
    if [[ $mode != *-config ]]; then
        commands+=(bc llvm-ar llvm-nm llvm-objcopy llvm-strip depmod openssl perl zstd fdtget)
    fi
    if [[ -n ${kgsl_checkout:-} ]]; then commands+=(modinfo); fi
fi
for program in "${commands[@]}"; do
    command -v "$program" >/dev/null || fail "Missing build dependency: $program"
done

pmaports=$(realpath "$2")
archive=$(realpath "$3")
[[ -f $archive ]] || fail "Missing kernel archive: $archive"
output_parent=$(cd -- "$(dirname -- "$4")" && pwd -P)
output=$output_parent/$(basename -- "$4")
[[ ! -e $output && ! -L $output ]] || fail "Output must be a new directory: $output"
work=$(mktemp -d "$output_parent/.marble-kernel.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

git -C "$pmaports" cat-file -e "$revision^{commit}" || fail "Missing pmaports revision: $revision"
git -C "$pmaports" archive "$revision" "$recipe_path" | tar -xf - -C "$work"
recipe=$work/$recipe_path
ln -s -- "$archive" "$recipe/$archive_name"
(
    cd -- "$recipe"
    awk '/^sha512sums="$/ { sums = 1; next } sums && /^"$/ { exit } sums { print }' APKBUILD |
        sha512sum -c --quiet -
)

tar -xJf "$archive" -C "$work"
source_dir=$work/linux-7.2.8
patches=("$recipe"/[0-9][0-9][0-9][0-9]-*.patch)
[[ ${#patches[@]} == 60 ]] || fail 'Expected 60 pmaports patches'
# The extracted kernel must not inherit the surrounding workspace's Git tree.
for patch in "${patches[@]}"; do
    GIT_CEILING_DIRECTORIES=$work git -C "$source_dir" apply --whitespace=nowarn "$patch"
done

bundle=$work/bundle
mkdir -- "$bundle"
script_directory=$(cd -- "$(dirname -- "$0")" && pwd -P)
fragments=()
if [[ $mode == halium-* ]]; then
    fragments+=("$script_directory/halium-kconfig.fragment")
fi
if [[ $mode == halium-camera-* || $mode == *-bt-camera-* ]]; then
    camera_stack="$script_directory/camera-7.2.8"
    (cd "$camera_stack" && sha256sum -c --quiet SHA256SUMS) ||
        fail 'Camera backport files do not match their manifest'
    for patch in "$camera_stack"/0*.patch; do
        GIT_CEILING_DIRECTORIES=$work git -C "$source_dir" apply --whitespace=nowarn "$patch"
    done
    fragments+=("$camera_stack/config.fragment")
fi
if [[ $mode == halium-sde-* ]]; then
    sde_stack="$script_directory/dpu-sde-7.2.8"
    (cd "$sde_stack" && sha256sum -c --quiet --strict SHA256SUMS) ||
        fail 'Marble SDE patches do not match their manifest'
    for patch in "$sde_stack"/0*.patch; do
        GIT_CEILING_DIRECTORIES=$work git -C "$source_dir" apply --whitespace=nowarn "$patch"
    done
fi
if [[ $mode == halium-sde-bt-config || $mode == halium-sde-kgsl-bt-build || $mode == *-bt-camera-* ]]; then
    bluetooth_stack="$script_directory/bluetooth"
    (cd "$bluetooth_stack" && sha256sum -c --quiet --strict KERNEL-SHA256SUMS) ||
        fail 'Marble Bluetooth kernel inputs do not match their manifest'
    for patch in "$bluetooth_stack"/marble-wcn6855-uart-{clock,rts}.patch; do
        GIT_CEILING_DIRECTORIES=$work git -C "$source_dir" apply --whitespace=nowarn "$patch"
    done
    fragments+=("$bluetooth_stack/halium-bluetooth-kconfig.fragment")
fi
if [[ $mode == *-tipc-build ]]; then
    tipc_fragment="$script_directory/halium-radio-tipc-kconfig.fragment"
    fragments+=("$tipc_fragment")
fi
if [[ $mode == dtb ]]; then
    dts=$source_dir/arch/arm64/boot/dts/qcom/${dtb_name%.dtb}.dts
    clang -E -nostdinc -I "$source_dir/include" -undef -D__DTS__ \
        -x assembler-with-cpp "$dts" -o "$work/marble.dts"
    dtc -I dts -O dtb -i "$(dirname -- "$dts")" -o "$bundle/$dtb_name" "$work/marble.dts"
else
    build_dir=$work/build
    mkdir -- "$build_dir"
    base_config=$recipe/config-xiaomi-marble.aarch64
    if [[ ${#fragments[@]} -gt 0 ]]; then
        "$source_dir/scripts/kconfig/merge_config.sh" -m -O "$build_dir" "$base_config" "${fragments[@]}"
    else
        cp -- "$base_config" "$build_dir/.config"
    fi
    unset LDFLAGS
    kbuild=(make --no-print-directory -C "$source_dir" O="$build_dir" ARCH=arm64 LLVM=1
        KBUILD_BUILD_VERSION=8-postmarketOS)
    "${kbuild[@]}" olddefconfig
    if [[ -n $tipc_fragment ]] && grep -Eq '^CONFIG_TIPC_(MEDIA_UDP|MEDIA_IB|CRYPTO|DIAG)=[my]' "$build_dir/.config"; then
        fail 'The Marble radio profile uses local TIPC sockets'
    fi
    if [[ ${#fragments[@]} -gt 0 ]]; then
        for fragment in "${fragments[@]}"; do
            while IFS= read -r setting; do
                [[ $setting == CONFIG_*=* ]] || continue
                grep -Fxq -- "$setting" "$build_dir/.config" || fail "Kconfig did not resolve $setting"
            done < "$fragment"
        done
        install -m 0644 "$build_dir/.config" "$bundle/.config"
    fi
    if [[ $mode != *-config ]]; then
        "${kbuild[@]}" -j "$jobs" Image modules "qcom/$dtb_name"
        if [[ -n ${kgsl_checkout:-} ]]; then
            "$script_directory/kgsl-7.2.8/build-module.sh" \
                "$kgsl_checkout" "$source_dir" "$build_dir" "$bundle/kgsl" "$jobs"
        fi
        install -m 0644 "$build_dir/arch/arm64/boot/Image" "$bundle/Image"
        install -m 0644 "$build_dir/arch/arm64/boot/dts/qcom/$dtb_name" "$bundle/$dtb_name"
        install -m 0644 "$build_dir/include/config/kernel.release" "$bundle/kernel.release"
        if [[ $mode == halium-sde-kgsl-bt-camera-build || $mode == *-tipc-build ]]; then
            install -m 0644 "$build_dir/Module.symvers" "$bundle/Module.symvers"
        fi
        release=$(cat "$bundle/kernel.release")
        [[ $release =~ ^7\.2\.8([.+_-][A-Za-z0-9.+_-]+)?$ ]] || fail "Unexpected kernel release: $release"
        "${kbuild[@]}" -j "$jobs" modules_install INSTALL_MOD_PATH="$bundle" INSTALL_MOD_STRIP=1
        modules=$bundle/lib/modules/$release
        rm -f -- "$modules/build" "$modules/source"
        [[ -s $modules/modules.dep ]] || fail "Missing module dependency index for $release"
        image_magic=$(od -An -tx1 -j56 -N4 "$bundle/Image" | tr -d ' \n')
        [[ $image_magic == 41524d64 ]] || fail 'Image lacks the arm64 Linux boot header'
    fi
fi

if [[ $mode != *-config ]]; then
    compatible=$(fdtget "$bundle/$dtb_name" / compatible)
    [[ " $compatible " == *' xiaomi,marble '* && " $compatible " == *' qcom,sm7475 '* ]] ||
        fail "Unexpected device-tree compatible list: $compatible"
fi
printf 'pmaports_revision=%s\nkernel_source=%s\nbuild_mode=%s\n' \
    "$revision" "$archive_name" "$mode" > "$bundle/SOURCE"
if [[ $mode == halium-sde-* ]]; then
    sde_sha=$(sha256sum "$sde_stack/SHA256SUMS" | awk '{print $1}')
    printf 'dpu_sde_patch_manifest_sha256=%s\n' "$sde_sha" >> "$bundle/SOURCE"
fi
if [[ -n ${bluetooth_stack:-} ]]; then
    bluetooth_sha=$(sha256sum "$bluetooth_stack/KERNEL-SHA256SUMS" | awk '{print $1}')
    printf 'bluetooth_kernel_manifest_sha256=%s\n' "$bluetooth_sha" >> "$bundle/SOURCE"
fi
if [[ -n $camera_stack ]]; then
    camera_sha=$(sha256sum "$camera_stack/SHA256SUMS" | awk '{print $1}')
    printf 'camera_kernel_manifest_sha256=%s\n' "$camera_sha" >> "$bundle/SOURCE"
fi
if [[ -n $tipc_fragment ]]; then
    printf 'radio_tipc_fragment_sha256=%s\n' "$(sha256sum "$tipc_fragment" | awk '{print $1}')" >> "$bundle/SOURCE"
fi
if [[ -n $camera_stack && $mode == *-build ]]; then
    for node in /soc@0/clock-controller@ade0000 /soc@0/isp@acb6000 \
        /soc@0/cci@ac15000 /soc@0/cci@ac16000 \
        /soc@0/phy@ace4000 /soc@0/phy@ace6000 /soc@0/phy@ace8000 \
        /soc@0/phy@acea000 /soc@0/phy@acec000 /soc@0/phy@acee000 \
        /soc@0/geniqup@9c0000/i2c@994000/pmic@c \
        /soc@0/cci@ac15000/i2c-bus@0/camera@1a /soc@0/rsc@17a00000/regulators-4; do
        [[ $(fdtget -t s "$bundle/$dtb_name" "$node" status) == disabled ]] ||
            fail "Expected the staged camera node to be disabled: $node"
    done
    printf 'camera_hardware=disabled\n' >> "$bundle/SOURCE"
fi
(
    cd -- "$bundle"
    find . -type f -print0 | sort -z | xargs -0 sha256sum > "$work/SHA256SUMS"
    mv -- "$work/SHA256SUMS" SHA256SUMS
    sha256sum -c --quiet SHA256SUMS
)
# Keep the bundle and destination on the same filesystem for atomic publication.
[[ ! -e $output && ! -L $output ]] || fail "Output must be a new directory: $output"
python3 -c 'import os, sys; os.rename(sys.argv[1], sys.argv[2])' "$bundle" "$output"
if [[ $mode == *-config ]]; then
    printf 'marble_mainline=ready|mode=%s|output=%s\n' "$mode" "$output"
else
    printf 'marble_mainline=ready|mode=%s|compatible=%s|output=%s\n' "$mode" "$compatible" "$output"
fi
