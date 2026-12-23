#!/usr/bin/env bash
set -euo pipefail

qrtr=$(realpath "${1:?linux-msm/qrtr source directory required}")
mapper=$(realpath "${2:?linux-msm/pd-mapper source directory required}")
output=$(realpath -m "${3:?new PD mapper output directory required}")

[[ $(uname -m) == aarch64 ]]
[[ $(git -C "$qrtr" rev-parse HEAD) == 29e36ae164389580a0f8ea7a7fdb728140ae978d ]]
[[ $(git -C "$mapper" rev-parse HEAD) == 34ae9570a7ab70850c84ba65bcc6994a73eabc79 ]]
mkdir "$output"
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT

git -C "$qrtr" archive HEAD | tar -x -C "$build" --one-top-level=qrtr
git -C "$mapper" archive HEAD | tar -x -C "$build" --one-top-level=mapper
meson setup "$build/qrtr-build" "$build/qrtr" --prefix "$build/qrtr-install" --libdir lib
meson compile -C "$build/qrtr-build"
meson install -C "$build/qrtr-build"

prefix="$build/qrtr-install"
make -C "$build/mapper" CC="${CC:-cc} -I$prefix/include -L$prefix/lib"
install -D -m 0755 "$build/mapper/pd-mapper" "$output/bin/pd-mapper"
install -D -m 0755 "$prefix/bin/qrtr-lookup" "$output/bin/qrtr-lookup"
install -D -m 0644 "$prefix/lib/libqrtr.so.1" "$output/lib/libqrtr.so.1"
install -D -m 0644 "$build/qrtr/LICENSE" "$output/licenses/qrtr.txt"
install -D -m 0644 "$build/mapper/LICENSE" "$output/licenses/pd-mapper.txt"
(
    cd "$output"
    sha256sum bin/* lib/* licenses/* > SHA256SUMS
)
