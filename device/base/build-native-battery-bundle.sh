#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
modules=$(realpath "${1:?matched kernel module directory required}")
symvers=$(realpath "${2:?matched kernel symbols required}")
firmware=$(realpath "${3:?Marble firmware directory required}")
output=$(realpath -m "${4:?new output directory required}")

mkdir "$output"
mkdir "$output/modules" "$output/firmware"
python3 "$platform/../kernel/stage-native-modules.py" "$modules" "$output/modules" \
    smp2p.ko qcom_q6v5_pas.ko qti_battery_charger_main.ko > "$output/modules.load"
python3 "$platform/../kernel/check-kernel-module-crcs.py" "$symvers" "$output/modules" --require-all
printf '%s\n' "${modules##*/}" > "$output/kernel.release"
install -m 0644 "$firmware"/{adsp2.mdt,adsp2.b{00..24},adsp2.b26,adspr.jsn,adspua.jsn} \
    "$output/firmware/"
(
    cd "$output"
    sha256sum kernel.release modules.load firmware/* modules/*.ko > SHA256SUMS
)
