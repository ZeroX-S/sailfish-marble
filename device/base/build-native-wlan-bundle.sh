#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
modules=$(realpath "${1:?matched vendor module tree required}")
symvers=$(realpath "${2:?matched kernel symbols required}")
driver=$(realpath "${3:?QCA6490 CLD driver required}")
firmware=$(realpath "${4:?verified QCA6490 firmware archive required}")
ini=$(realpath "${5:?verified device WLAN configuration required}")
output=$(realpath -m "${6:?new output directory required}")

mkdir "$output"
mkdir "$output/modules" "$output/firmware"
python3 "$platform/../kernel/stage-native-modules.py" "$modules" "$output/modules" \
    qrtr-mhi.ko cnss2.ko cnss_prealloc.ko cnss_nl.ko cnss_utils.ko cfg80211.ko > "$output/modules.load"
install -m 0644 "$driver" "$output/modules/qca_cld3_qca6490.ko"
printf '%s\n' qca_cld3_qca6490.ko >> "$output/modules.load"
python3 "$platform/../kernel/check-kernel-module-crcs.py" "$symvers" "$output/modules" --require-all
printf '%s\n' "${modules##*/}" > "$output/kernel.release"
tar -xzf "$firmware" -C "$output/firmware"
for file in amss.bin m3.bin bd_m16t.elf; do
    test -s "$output/firmware/qca6490/$file"
done
install -D -m 0644 "$ini" "$output/firmware/qca6490/WCNSS_qcom_cfg.ini"
install -D -m 0644 "$ini" \
    "$output/firmware/wlan/qca_cld/qca_cld3_qca6490/WCNSS_qcom_cfg.ini"
"$platform/../peripherals/wlan/apply-qca6490-config.sh" "$output"
(
    cd "$output"
    sha256sum kernel.release modules.load > SHA256SUMS
    find firmware modules -type f -print0 | sort -z | xargs -0 sha256sum >> SHA256SUMS
)
