#!/bin/bash
# Assemble the checked component releases for one private sidecar installation.
set -euo pipefail
export LC_ALL=C

if [[ $# -lt 4 || $# -gt 6 ]]; then
    printf 'Usage: %s HWC2_BUILD WLAN_BUILD MTP_BUILD NEW_OUTPUT_DIRECTORY [PHYSICAL_RADIO_BUILD [WLAN_STATION_BUILD]]\n' "$0" >&2
    exit 2
fi
graphics=$(cd -- "$1" && pwd -P)
wlan=$(cd -- "$2" && pwd -P)
mtp=$(cd -- "$3" && pwd -P)
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
parent=$(cd -- "$(dirname -- "$4")" && pwd -P)
output=$parent/$(basename -- "$4")
[[ ! -e $output && ! -L $output ]]
(cd "$graphics/rpm" && shasum -a 256 -c SHA256SUMS)
(cd "$graphics" && shasum -a 256 -c hwc2-assets-archive.sha256)
(cd "$wlan" && shasum -a 256 -c SHA256SUMS)
(cd "$mtp" && shasum -a 256 -c SHA256SUMS)
radio=
if [[ $# -ge 5 ]]; then
    radio=$(cd -- "$5" && pwd -P)
    (cd "$radio" && shasum -a 256 -c SHA256SUMS)
fi
station=
if [[ $# == 6 ]]; then
    station=$(cd -- "$6" && pwd -P)
    (cd "$station" && shasum -a 256 -c SHA256SUMS)
fi

stage=$(mktemp -d "$parent/.marble-core.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
copy=(cp)
case "$(uname -s)" in
    Darwin) copy+=(-c) ;;
    Linux) copy+=(--reflink=auto) ;;
esac
mkdir "$stage/rpm"
"${copy[@]}" -- "$graphics"/rpm/*.rpm "$wlan"/*.rpm "$mtp"/*.rpm "$stage/rpm/"
if [[ -n $radio ]]; then
    "${copy[@]}" -- "$radio"/adaptation-marble-halium-physical-radio-0.1-2.aarch64.rpm "$stage/rpm/"
fi
if [[ -n $station ]]; then
    station_rpms=("$station"/adaptation-marble-halium-wlan-station-*.aarch64.rpm)
    [[ ${#station_rpms[@]} == 1 && -f ${station_rpms[0]} ]]
    case ${station_rpms[0]##*/} in
        adaptation-marble-halium-wlan-station-0.1-1.aarch64.rpm|adaptation-marble-halium-wlan-station-0.2-[12].aarch64.rpm) ;;
        *) printf 'Unsupported WLAN station package\n' >&2; exit 1 ;;
    esac
    "${copy[@]}" -- "${station_rpms[0]}" "$stage/rpm/"
fi
"${copy[@]}" -- "$graphics/marble-hwc2-assets.tar.gz" "$stage/hwc2.tar.gz"
tar -xOzf "$stage/hwc2.tar.gz" ./hwc2-hardware.sha256 > "$stage/hwc2.sha256"
"${copy[@]}" -- "$wlan/marble-wlan-assets.tar.gz" "$stage/wlan.tar.gz"
"${copy[@]}" -- "$wlan/wlan-assets.sha256" "$stage/wlan.sha256"
"${copy[@]}" -- "$source/install-sidecar-core.sh" "$source/prepare-sidecar-home.sh" "$stage/"
(
    cd "$stage"
    shasum -a 256 ./*.sh ./*.sha256 ./*.tar.gz ./rpm/*.rpm > SHA256SUMS
    shasum -a 256 -c SHA256SUMS
)
python3 -c 'import os, sys; os.rename(sys.argv[1], sys.argv[2])' "$stage" "$output"
(cd "$output"; shasum -a 256 SHA256SUMS)
