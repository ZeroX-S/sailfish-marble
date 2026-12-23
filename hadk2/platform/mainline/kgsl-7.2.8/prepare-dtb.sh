#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 2 ]]; then
    printf 'Usage: %s MARBLE_MAINLINE_DTB NEW_KGSL_DTB\n' "$0" >&2
    exit 2
fi
input=$1
output=$2
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
[[ ! -e $output && ! -L $output ]] || { printf 'Output already exists\n' >&2; exit 1; }

gpu=/soc@0/gpu@3d00000
gmu=/soc@0/gmu@3d6a000
zap=$gpu/zap-shader
[[ $(fdtget -t s "$input" / compatible) == *xiaomi,marble* ]] &&
    [[ $(fdtget -t s "$input" "$gpu" compatible) == 'qcom,adreno-730.1 qcom,adreno' ]] &&
    [[ $(fdtget -t s "$input" "$gpu" status) == okay ]] &&
    [[ $(fdtget -t s "$input" "$gmu" compatible) == 'qcom,adreno-gmu-730.1 qcom,adreno-gmu' ]] &&
    [[ $(fdtget -t s "$input" "$zap" firmware-name) == qcom/sm8475/xiaomi/marble/a730_zap.mbn ]] ||
    { printf 'Unexpected Marble mainline GPU device tree\n' >&2; exit 1; }

work=$(mktemp -d "$output.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
temporary=$work/gpu.dtb
cp -- "$input" "$temporary"
# Use the model and chip ID in the stock Marble DT, with the standard GMU match.
fdtput -t s "$temporary" "$gpu" compatible qcom,adreno-gpu-gen7-4-0 qcom,adreno
fdtput -t x "$temporary" "$gpu" qcom,chipid 07030002
# The chip ID is shared. Without this string KGSL reports Adreno730v3.
fdtput -t s "$temporary" "$gpu" qcom,gpu-model Adreno725v1
fdtput -t s "$temporary" "$zap" firmware-name a730_zap.mdt
[[ $(fdtget -t s "$temporary" "$gpu" compatible) == 'qcom,adreno-gpu-gen7-4-0 qcom,adreno' ]]
[[ $(fdtget -t x "$temporary" "$gpu" qcom,chipid) == 7030002 ]]
[[ $(fdtget -t s "$temporary" "$zap" firmware-name) == a730_zap.mdt ]]

gem=/soc@0/interconnect@19100000
mc=/interconnect-1
for provider in "$gem" "$mc"; do
    [[ $(fdtget -t u "$input" "$provider" '#interconnect-cells') == 2 ]]
done
gem_id=$(fdtget -t x "$input" "$gem" phandle)
mc_id=$(fdtget -t x "$input" "$mc" phandle)
for rate in 220 285 324 364 439 515 580; do
    fdtget "$input" "$gpu/opp-table/opp-${rate}000000" opp-hz >/dev/null
done
clang -E -P -nostdinc -undef -x assembler-with-cpp \
    -DGPU_GEM_NOC="0x$gem_id" -DGPU_MC_VIRT="0x$mc_id" "$here/gpu-bandwidth.dtso" |
    dtc -@ -I dts -O dtb -o "$work/bandwidth.dtbo" -
fdtoverlay -i "$temporary" -o "$work/output.dtb" "$work/bandwidth.dtbo"
[[ $(fdtget -t s "$work/output.dtb" "$gpu" qcom,gpu-model) == Adreno725v1 ]]
[[ $(fdtget -t x "$work/output.dtb" "$gpu" interconnects) == "$gem_id 3 7 $mc_id 1 7" ]]
for rate in 220 285 324 364 439 515 580; do
    [[ $(fdtget -t u "$work/output.dtb" "$gpu/opp-table/opp-${rate}000000" opp-peak-kBps) -gt 0 ]]
done
chmod 0644 "$work/output.dtb"
mv -- "$work/output.dtb" "$output"
printf 'marble_kgsl_dtb=ready|chip_id=0x07030002|gpu=gen7-4-0|zap=a730_zap.mdt|stock_clock_rates=7\n'
