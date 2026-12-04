#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
modules=$(realpath "${1:?matched kernel module directory required}")
symvers=$(realpath "${2:?matched kernel symbol table required}")
audio=$(realpath "${3:?rebuilt audio-kernel module directory required}")
firmware=$(realpath "${4:?Marble AW882xx amplifier firmware required}")
output=$(realpath -m "${5:?new audio bundle output directory}")
test -s "$audio/Module.symvers"
test -s "$firmware"

mkdir "$output"
mkdir "$output/modules" "$output/firmware"
python3 "$platform/../../kernel/stage-native-modules.py" --overlay "$audio" "$modules" "$output/modules" \
    pinctrl_lpi_dlkm.ko wcd9xxx_dlkm.ko nvmem_qcom-spmi-sdam.ko qcom-hv-haptics.ko \
    swr_haptics_dlkm.ko wcd938x_slave_dlkm.ko \
    qrtr-smd.ko machine_dlkm.ko aw882xx_dlkm.ko swr_dmic_dlkm.ko stub_dlkm.ko \
    lpass_cdc_va_macro_dlkm.ko lpass_cdc_wsa_macro_dlkm.ko lpass_cdc_wsa2_macro_dlkm.ko \
    wcd937x_slave_dlkm.ko adsp_loader_dlkm.ko audio_pkt_dlkm.ko q6_dlkm.ko > "$output/modules.load"

cat "$symvers" "$audio/Module.symvers" > "$output/Module.symvers"
python3 "$platform/../../kernel/check-kernel-module-crcs.py" "$output/Module.symvers" "$output/modules" --require-all
printf '%s\n' "${modules##*/}" > "$output/kernel.release"
install -m 0644 "$firmware" "$output/firmware/aw882xx_acf.bin"
(
    cd "$output"
    sha256sum kernel.release modules.load firmware/* modules/*.ko > SHA256SUMS
)
