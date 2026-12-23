#!/usr/bin/env bash
set -eo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
export ANDROID_ROOT=$(realpath "$1")
repo_launcher=$(realpath "$2")
jobs=${3:-2}
[[ $(id -u) != 0 && $(uname -m) == x86_64 && "$jobs" =~ ^[1-9][0-9]*$ ]]

cd "$ANDROID_ROOT"
test -f build/envsetup.sh
test -s cts/Android.bp
test -s cts/tests/tests/bionic/Android.bp
test -f vendor/xiaomi/marble/BoardConfigVendor.mk
test -f vendor/xiaomi/sm8450-common/BoardConfigVendor.mk
install -D -m 0755 "$repo_launcher" .repo/marble-tools/repo
export PATH="$PWD/.repo/marble-tools:$PATH"
export VENDOR=xiaomi DEVICE=marble HABUILD_DEVICE=marble PORT_ARCH=aarch64
export MARBLE_HADK_SLOT=b

source_manifest=.repo/marble-build-manifest.xml
if [[ ! -s "$source_manifest" ]]; then
    repo manifest -r -o "$source_manifest"
fi

bash "$platform/stage-marble-hybris-build.sh" "$ANDROID_ROOT"
patch_revision=$(git -C hybris-patches rev-parse HEAD)
record=.repo/marble-applied-hybris-patches
if [[ ! -f "$record" ]]; then
    export GIT_COMMITTER_NAME='Marble HADK build' GIT_COMMITTER_EMAIL=marble-hadk@localhost
    bash hybris-patches/apply-patches.sh --mb
    printf '%s\n' "$patch_revision" > "$record"
fi
grep -Fx "$patch_revision" "$record"

source build/envsetup.sh
breakfast "$DEVICE"
make -j"$jobs" HYBRIS_FSTABS=device/xiaomi/sm8450-common/rootdir/etc/fstab.qcom \
    hybris-hal droidmedia vendorbootimage vendor_dlkmimage

product="$ANDROID_ROOT/out/target/product/marble"
sha256sum "$source_manifest" "$product/hybris-boot.img" "$product/hybris-recovery.img" \
    "$product/vendor_boot.img" "$product/vendor_dlkm.img"
printf '%s\n' 'marble_hybris_hal=ready'
