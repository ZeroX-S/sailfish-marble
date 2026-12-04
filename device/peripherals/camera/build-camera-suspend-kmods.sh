#!/bin/sh
set -eu

kernel=/var/lib/marble-hadk/android-source/kernel/xiaomi/sm8450
modules=/var/lib/marble-hadk/android-source/kernel/xiaomi/sm8450-modules
kernel_output_base=/var/lib/marble-hadk/marble-core-pidns
baseline=/var/lib/marble-hadk/build-modem-gnss/combined/lib/modules/5.10.245-gki-g992742f9cdcc
mmrm_symvers=/var/lib/marble-hadk/marble-display-work/modules-v2/qcom/opensource/mmrm-driver/Module.symvers
output=/var/lib/marble-hadk/build-camera-suspend/camera
work=/var/lib/marble-hadk/build-camera-suspend/camera-work
kernel_output=/var/lib/marble-hadk/build-camera-suspend/kernel-output
toolroot=/var/lib/marble-hadk/build-camera-suspend/toolroot
x86root=/var/lib/marble-hadk/build-camera-suspend/x86root
runner_source=/var/lib/marble-hadk/build-camera-suspend/chroot-llvm-runner.c
runner=$toolroot/usr/bin/chroot-llvm-runner

test "$(git -c safe.directory="$kernel" -C "$kernel" rev-parse HEAD)" = 992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0
test "$(git -c safe.directory="$modules" -C "$modules" rev-parse HEAD)" = eeab9528c72c99a6d54e8b5831f66f9f5bb329a7
test -s "$kernel_output_base/Module.symvers"
test -s "$mmrm_symvers"
test -d "$baseline"
test -x "$toolroot/usr/bin/make"
test -x "$x86root/usr/bin/clang-19"
test -x "$x86root/lib64/ld-linux-x86-64.so.2"
test -s "$runner_source"
openssl_headers=$toolroot/devroot/usr/include
cc -O2 -Wall -Wextra -Werror "$runner_source" -o "$runner"

case "$work:$output:$kernel_output" in /var/lib/marble-hadk/build-camera-suspend/*) ;; *) exit 2 ;; esac
clear_dir()
{
    directory=$1
    mkdir -p "$directory"
    for item in "$directory"/* "$directory"/.[!.]* "$directory"/..?*; do
        [ -e "$item" ] || [ -L "$item" ] || continue
        rm -rf "$item"
    done
}
clear_dir "$work"
clear_dir "$output"
clear_dir "$kernel_output"
mkdir -p "$work/camera-src" "$work/supplier-src" "$output/modules" "$kernel_output"

# The pinned build output contains x86_64 host utilities from its original
# builder. Use a private overlay and rebuild only Kbuild host tools natively.
cp -R "$kernel_output_base/include" "$kernel_output/include"
cp -R "$kernel_output_base/arch" "$kernel_output/arch"
cp -R "$kernel_output_base/kernel" "$kernel_output/kernel"
cp -R "$kernel_output_base/usr" "$kernel_output/usr"
cp -R "$kernel_output_base/certs" "$kernel_output/certs"
cp -R "$kernel_output_base/security" "$kernel_output/security"
cp -R "$kernel_output_base/scripts" "$kernel_output/scripts"
rm -f "$kernel_output/scripts/unifdef" "$kernel_output/scripts/basic/fixdep" \
    "$kernel_output/scripts/basic/cc-wrapper" \
    "$kernel_output/scripts/mod/modpost" "$kernel_output/scripts/recordmcount" \
    "$kernel_output/scripts/mod/mk_elfconfig" "$kernel_output/scripts/kallsyms" \
    "$kernel_output/scripts/sorttable" \
    "$kernel_output/scripts/dtc/dtc" "$kernel_output/scripts/genksyms/genksyms" \
    "$kernel_output/scripts/selinux/genheaders/genheaders" \
    "$kernel_output/scripts/selinux/mdp/mdp" "$kernel_output/scripts/objtool/objtool" \
    "$kernel_output/scripts/sign-file" "$kernel_output/scripts/extract-cert" \
    "$kernel_output/scripts/asn1_compiler"
for item in "$kernel_output_base"/* "$kernel_output_base"/.[!.]*; do
    [ -e "$item" ] || continue
    name=${item##*/}
    case "$name" in scripts|include|arch|kernel|usr|certs|security|.thinlto-cache) continue ;; esac
    case "$name" in
        .config|Module.symvers|modules.order|modules.builtin|modules.builtin.modinfo|Makefile|.missing-syscalls.d|.version)
            cp -p "$item" "$kernel_output/$name" ;;
        *) ln -s "$item" "$kernel_output/$name" ;;
    esac
done
mkdir -p "$kernel_output/.thinlto-cache"
touch "$kernel_output/include/config/auto.conf" "$kernel_output/include/config/auto.conf.cmd"
ln -sf ../aarch64-linux-gnu/openssl/opensslconf.h "$openssl_headers/openssl/opensslconf.h"
ln -sf ../aarch64-linux-gnu/openssl/configuration.h "$openssl_headers/openssl/configuration.h"
cp -R "$modules/qcom/opensource/camera-kernel/." "$work/camera-src/"
for dir in drivers/clk/qcom drivers/mfd drivers/regulator drivers/misc drivers/media/platform/msm/synx; do
    mkdir -p "$work/supplier-src/$dir"
    cp -R "$kernel/$dir/." "$work/supplier-src/$dir/"
done

# Run pinned x86_64 Android LLVM binaries in the private runtime rooted under
# build-camera-suspend. No host /lib64 path or system package database changes.
make_llvm_wrapper()
{
    name=$1
    target=$2
    extra=${3:-}
    cat > "$toolroot/usr/bin/$name" <<WRAPPER
#!/bin/sh
PATH=/usr/bin:/bin
export PATH
host_cwd=\$(pwd -P)
case "\$host_cwd" in
    /var/lib/marble-hadk/android-source|/var/lib/marble-hadk/android-source/*|\
    /var/lib/marble-hadk/marble-core-pidns|/var/lib/marble-hadk/marble-core-pidns/*|\
    /var/lib/marble-hadk/build-camera-suspend|/var/lib/marble-hadk/build-camera-suspend/*)
        root_cwd="\$host_cwd" ;;
    *) root_cwd=/ ;;
esac
exec "$runner" "$x86root" "\$root_cwd" /usr/bin/"$target" $extra "\$@"
WRAPPER
    chmod 0755 "$toolroot/usr/bin/$name"
}

make_llvm_wrapper clang clang-19 '-resource-dir=/usr/lib/clang/19 -B/usr/bin'
make_llvm_wrapper clang++ clang-19 '-resource-dir=/usr/lib/clang/19 -B/usr/bin -x c++'
make_llvm_wrapper clang-19 clang-19 '-resource-dir=/usr/lib/clang/19 -B/usr/bin'
for name in lld ld.lld llvm-ar llvm-ranlib llvm-nm llvm-objdump llvm-objcopy \
    llvm-readobj llvm-readelf llvm-size llvm-strings llvm-cxxfilt llvm-symbolizer \
    llvm-profdata llvm-ifs llvm-as llvm-dis llvm-link llvm-strip llvm-config; do
    if [ -e "$x86root/usr/bin/$name" ]; then make_llvm_wrapper "$name" "$name"; fi
done
export PATH="$toolroot/usr/bin:$kernel_output/host-tools:$PATH"
export PKG_CONFIG_PATH="$toolroot/devroot/usr/lib/aarch64-linux-gnu/pkgconfig"
export PKG_CONFIG_SYSROOT_DIR="$toolroot/devroot"
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=safe.directory
export GIT_CONFIG_VALUE_0="$kernel"

make -j4 -C "$kernel" O="$kernel_output" \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 HOSTCC=gcc HOSTCXX=g++ scripts \
    > "$work/host-tools.log" 2>&1

make -j4 -C "$kernel" O="$kernel_output" \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 HOSTCC=gcc HOSTCXX=g++ prepare \
    > "$work/prepare.log" 2>&1

{
    printf '%s\n' 'source_commit=992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0'
    printf '%s\n' 'external_modules_commit=eeab9528c72c99a6d54e8b5831f66f9f5bb329a7'
    printf '%s\n' 'kernel_release=5.10.245-gki-g992742f9cdcc'
    printf '%s\n' 'CONFIG_LTO_CLANG_THIN= (explicit make variable)'
    printf '%s\n' 'llvm=clang-r536225 via isolated x86_64 runtime'
} > "$work/build-inputs.txt"

make -j4 -C "$kernel" O="$kernel_output" M="$work/camera-src" CONFIG_LTO_CLANG_THIN= \
    ARCH=arm64 LLVM=1 LLVM_IAS=1 HOSTCC=gcc HOSTCXX=g++ \
    CAMERA_KERNEL_ROOT="$work/camera-src" KERNEL_ROOT="$kernel" MODNAME=camera \
    TARGET_PRODUCT=lineage_marble KBUILD_EXTRA_SYMBOLS="$mmrm_symvers" modules \
    > "$work/build.log" 2>&1

cp "$work/camera-src/camera.ko" "$output/modules/camera.ko"
find "$baseline" -type f -name camera.ko -print | grep -q . && {
    printf '%s\n' 'unexpected baseline duplicate: camera.ko' >&2
    exit 1
}

# Rebuild only the six missing in-tree suppliers as external modules. The
# writable objects and Module.symvers files stay in camera-work.
build_supplier()
{
    directory=$1
    name=$2
    location=$work/supplier-src/$directory
    make -j4 -C "$kernel" O="$kernel_output" M="$location" CONFIG_LTO_CLANG_THIN= \
        ARCH=arm64 LLVM=1 LLVM_IAS=1 HOSTCC=gcc HOSTCXX=g++ "$name" \
        >> "$work/suppliers.log" 2>&1
    test -s "$location/$name"
    find "$baseline" -type f -name "$name" -print | grep -q . && {
        printf 'unexpected baseline duplicate: %s\n' "$name" >&2
        exit 1
    }
    cp "$location/$name" "$output/modules/$name"
}

build_supplier drivers/mfd qcom-i2c-pmic.ko
build_supplier drivers/regulator qcom_pm8008-regulator.ko
build_supplier drivers/clk/qcom camcc-waipio.ko
build_supplier drivers/misc wl2866d_ldo.ko
build_supplier drivers/media/platform/msm/synx qcom_ipc_lite.ko
build_supplier drivers/media/platform/msm/synx synx-driver.ko

cat > "$output/modules.load" <<'MODULES'
qcom-i2c-pmic.ko
qcom_pm8008-regulator.ko
camcc-waipio.ko
wl2866d_ldo.ko
qcom_ipc_lite.ko
synx-driver.ko
camera.ko
MODULES
printf '%s\n' 5.10.245-gki-g992742f9cdcc > "$output/kernel.release"
(cd "$output" && sha256sum modules/*.ko modules.load kernel.release > SHA256SUMS)

printf 'marble_camera_kmods=ready|new_modules=%s|kernel_release=%s\n' \
    "$(find "$output/modules" -type f -name '*.ko' | wc -l | tr -d ' ')" \
    "$(cat "$output/kernel.release")"
