#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C

if [[ $# != 6 || $(uname -s):$(uname -m) != Linux:aarch64 ]]; then
    printf 'Usage (ARM64 Linux): %s FIRMWARE_DIR REGISTRY_ARCHIVE FASTRPC_MODULE FASTRPC_SHA256 QT_CONFIG_DIR NEW_OUTPUT_DIR\n' "$0" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
firmware=$(realpath -e -- "$1")
registry=$(realpath -e -- "$2")
module=$(realpath -e -- "$3")
module_sha=$4
qt=$(realpath -e -- "$5")
parent=$(cd -- "$(dirname -- "$6")" && pwd -P)
output=$parent/$(basename -- "$6")
[[ ! -e $output && ! -L $output && $module_sha =~ ^[a-f0-9]{64}$ ]]
printf '%s  %s\n' "$module_sha" "$module" | sha256sum -c -
vermagic=$(modinfo -F vermagic "$module")
[[ $vermagic == '7.2.8 '* && $vermagic == *' aarch64' && $(modinfo -F name "$module") == fastrpc ]]
(cd "$firmware"; sha256sum -c --strict SENSOR-FIRMWARE-SHA256SUMS)
(cd "$qt"; sha256sum -c --strict SHA256SUMS)

work=$(mktemp -d -- "$parent/.marble-sensors.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
spec=$source/../rpm/adaptation-marble-halium-sensors.spec
name=$(rpmspec -q --srpm --qf '%{name}' "$spec")
version=$(rpmspec -q --srpm --qf '%{version}' "$spec")
package=$work/$name-$version
assets=$package/assets
mkdir -p "$work"/{rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS},registry,out} \
    "$package/firmware" "$assets/registry-bin" "$assets/registry-seed"

tar --no-same-owner -xzf "$registry" -C "$work/registry"
find "$work/registry" \( -name '._*' -o -name '.DS_Store' \) -depth -delete
(
    cd "$work/registry"
    sha256sum -c --strict SENSOR-RUNTIME-SHA256SUMS >/dev/null
    sha256sum -c --strict SENSOR-RW-SHA256SUMS >/dev/null
)
cp -p -- "$work/registry/sensor-rw/bin/"* "$assets/registry-bin/"
install -m 0755 "$work/registry/sensor-rw/chroot-drop" "$assets/chroot-drop"
seed=$work/registry/sensor-runtime/hexagonfs/sm8475/Xiaomi/marble
cp -R -- "$seed/socinfo" "$assets/registry-seed/"
mkdir "$assets/registry-seed/sensors"
cp -R -- "$seed/sensors/"{config,registry,sns_reg.conf} "$assets/registry-seed/sensors/"
[[ -z $(find "$assets" ! -type f ! -type d -print) ]]
while read -r _ relative; do
    case "$relative" in
        qcom/sm8475/xiaomi/marble/slpi2.mdt|qcom/sm8475/xiaomi/marble/slpi2.b[0-9][0-9]|\
        qcom/sm8475/xiaomi/marble/slpir.jsn|qcom/sm8475/xiaomi/marble/slpius.jsn) ;;
        *) exit 2 ;;
    esac
    install -D -m 0644 "$firmware/$relative" "$package/firmware/$relative"
done < "$firmware/SENSOR-FIRMWARE-SHA256SUMS"
install -m 0644 "$firmware/SENSOR-FIRMWARE-SHA256SUMS" "$assets/firmware.sha256"
install -m 0644 "$module" "$assets/fastrpc.ko"
cc -std=gnu11 -Os -static -Wall -Wextra -Werror -s "$source/run-sensor-with-qrtr.c" \
    -o "$assets/run-sensor-with-qrtr"
(
    cd "$assets"
    metadata=$(find . \( -name '._*' -o -name '.DS_Store' \) -print)
    [[ -z "$metadata" ]]
    find . -type f -print0 | sort -z | xargs -0 sha256sum > "$work/asset-sha256"
    mv "$work/asset-sha256" SHA256SUMS
)
cp -p -- "$qt/sensord-hybris.conf" "$package/"
cp -p -- "$qt/xdg/QtProject/Sensors.conf" "$package/"
cp -p -- "$source"/{prepare-sidecar-sensors.sh,start-sidecar-sensors.sh,97-marble-sensor-prepare.conf,90-marble-sensor-hal.conf} \
    "$source"/marble-halium-sensor-{prepare,registry,hal}.service "$package/"

tar --exclude='._*' --exclude='.DS_Store' -C "$work" -czf "$work/rpmbuild/SOURCES/$name-$version.tar.gz" "$name-$version"
rpmbuild --define "_topdir $work/rpmbuild" --target aarch64 -bb "$spec"
install -m 0644 "$work/rpmbuild/RPMS/aarch64/$name"-*.aarch64.rpm "$work/out/"
(cd "$work/out"; sha256sum ./*.rpm > SHA256SUMS)
mv -T "$work/out" "$output"
