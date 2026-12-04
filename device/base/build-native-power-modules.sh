#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
source_dir=$(realpath "${1:?matched kernel module directory required}")
symvers=$(realpath "${2:?matched kernel symbols required}")
output=$(realpath -m "${3:?new output directory required}")
mkdir "$output"
for module in reboot-mode qcom-pon mtd mtdoops pm8941-pwrkey rtc-pm8xxx; do
    install -m 0644 "$source_dir/$module.ko" "$output/"
done
python3 "$platform/../kernel/check-kernel-module-crcs.py" "$symvers" "$output" --require-all
printf '%s\n' "${source_dir##*/}" > "$output/kernel.release"
(cd "$output" && sha256sum kernel.release *.ko > SHA256SUMS)
