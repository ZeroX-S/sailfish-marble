#!/usr/bin/env bash
export COPYFILE_DISABLE=1
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
modules=$(realpath "${1:?paired kernel module directory with modules.dep required}")
camera=$(realpath "${2:?matched camera.ko required}")
mmrm=$(realpath "${3:?matched msm-mmrm.ko required}")
symvers=$(realpath "${4:?paired kernel and MMRM symbol table required}")
output=$(realpath -m "${5:?new camera bundle output directory required}")

build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
mkdir -p "$build/overlay" "$build/bundle/modules"
install -m 0644 "$camera" "$build/overlay/camera.ko"
install -m 0644 "$mmrm" "$build/overlay/msm-mmrm.ko"
bundle=$build/bundle
python3 "$platform/stage-native-modules.py" "$modules" "$bundle/modules" --overlay "$build/overlay" \
    camcc-waipio.ko qcom-i2c-pmic.ko qcom_pm8008-regulator.ko camera.ko > "$bundle/modules.load"
python3 "$platform/check-kernel-module-crcs.py" "$symvers" "$bundle/modules" --require-all
printf '%s\n' "${modules##*/}" > "$bundle/kernel.release"
install -m 0755 "$platform/probe-native-camera-kernel.sh" "$bundle/"
(cd "$bundle" && sha256sum modules/*.ko modules.load kernel.release probe-native-camera-kernel.sh > SHA256SUMS)
mkdir "$output"
tar --exclude='._*' --exclude='.DS_Store' --owner=0 --group=0 -C "$bundle" -czf "$output/marble-native-camera.tar.gz" .
(cd "$output" && sha256sum marble-native-camera.tar.gz > SHA256SUMS)
