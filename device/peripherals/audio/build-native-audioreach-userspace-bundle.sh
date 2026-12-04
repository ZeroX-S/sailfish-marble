#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
graph=$(realpath "${1:?AudioReach Graph Services build output}")
agm=$(realpath "${2:?AudioReach AGM build output}")
output=$(realpath -m "${3:?new output directory}")

mkdir "$output"
mkdir "$output/lib" "$output/bin"
for library in libacdb libar_osal libar_util libgpr libar_gsl libspfheaders libats; do
    install -m 0755 "$graph/prefix/lib/$library.so" "$output/lib/$library.so"
done
install -m 0755 "$agm/prefix/lib/libagm.so" "$output/lib/libagm.so"
install -m 0755 "$agm/prefix/lib/"{libsndcardparser,libagm_mixer_plugin,libagm_pcm_plugin}.so "$output/lib/"
install -m 0755 "$agm/prefix-tinyalsa/lib/libtinyalsa.so" "$output/lib/"
if [[ -n ${4:-} ]]; then
    pal=$(realpath "$4")
    install -m 0755 "$pal/prefix/lib/"{libpal,libaudioroute,libtinycompress,libmarble-pal-compat}.so "$output/lib/"
    install -m 0755 "$pal/probe-audioreach-pal" "$output/bin/"
fi
for file in "$output"/lib/*.so; do
    if readelf -d "$file" | grep -E 'RPATH|RUNPATH' >/dev/null; then
        patchelf --remove-rpath "$file"
    fi
done
install -m 0755 "$graph/probe-audioreach-acdb" "$agm/probe-audioreach-agm" \
    "$platform/probe-ukee-audioreach-graphs.sh" "$output/bin/"
(
    cd "$output"
    sha256sum bin/* lib/* > SHA256SUMS
)
