#!/usr/bin/env bash
export COPYFILE_DISABLE=1
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
image=$(realpath "${1:?verified modem_b FAT image required}")
rmtfs=$(realpath "${2:?matched read-only RMTFS runtime archive required}")
mapper=$(realpath "${3:?verified PD mapper runtime archive required}")
qmicli=$(realpath "${4:?matching aarch64 qmicli required}")
qrtr=$(realpath "${5:?matched qrtr-smd.ko required}")
symvers=$(realpath "${6:?paired kernel symbol table required}")
output=$(realpath -m "${7:?new modem bundle output directory required}")

[[ $(uname -m) == aarch64 ]]
printf '%s  %s\n' \
    a8dbae47ecb3bc7129fde5ea058d7bc90139633788ef61b774a20e3c5bb45bae "$image" \
    c3e8f51576751b3fd8547eaebe593feb59077757eac77ddf0761e46b7fcab72b "$rmtfs" \
    1f864f5af7fbe0a37017199aa278617d0bcbdb9e8839c0964144b2e3158aa1e5 "$mapper" \
    b54ffcd95362f0c0f7d6ad9e357cd00ab547df335b8a65c62ccbb7eedd5f0738 "$qmicli" \
    dd98dd08e1ecbf8d0e77f33c5ee38d5cb162e65244c62398f7bac66945a3682a "$qrtr" | sha256sum -c
extractor=$(command -v 7zz || command -v 7z)

build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
bundle=$build/bundle
mkdir -p "$bundle/rmtfs" "$bundle/mapper" "$bundle/lib"
"$extractor" x -y "-o$bundle" "$image" 'image/modem.b*' 'image/modem.mdt' 'image/modemr.jsn'
test -s "$bundle/image/modem.mdt"
test -s "$bundle/image/modem.b00"
tar -xzf "$rmtfs" -C "$bundle/rmtfs"
(cd "$bundle/rmtfs" && sha256sum -c SHA256SUMS)
tar -xzf "$mapper" -C "$bundle/mapper"
install -m 0644 "$qrtr" "$bundle/rmtfs/modules/qrtr-smd.ko"
printf '%s\n' qrtr-smd.ko >> "$bundle/rmtfs/modules.load"
python3 "$platform/check-kernel-module-crcs.py" "$symvers" "$bundle/rmtfs/modules" --require-all
modinfo -F vermagic "$bundle/rmtfs/modules/msm_sharedmem.ko" | cut -d' ' -f1 > "$bundle/kernel.release"

install -m 0755 "$qmicli" "$bundle/qmicli"
ldd "$qmicli" > "$build/dependencies"
if grep -Fq 'not found' "$build/dependencies"; then cat "$build/dependencies" >&2; exit 1; fi
awk '$2 == "=>" && $3 ~ /^\// { print $3 } $1 ~ /^\/[^ ]*ld-linux/ { print $1 }' "$build/dependencies" |
    sort -u | while IFS= read -r library; do install -m 0755 "$library" "$bundle/lib/"; done
test -x "$bundle/lib/ld-linux-aarch64.so.1"
install -m 0755 "$platform/probe-native-modem-qmi.sh" "$bundle/"
(
    cd "$bundle"
    sha256sum image/* qmicli lib/* mapper/bin/* mapper/lib/* rmtfs/rmtfs rmtfs/lib/* rmtfs/modules/*.ko \
        rmtfs/modules.load kernel.release probe-native-modem-qmi.sh > SHA256SUMS
)
mkdir "$output"
tar --exclude='._*' --exclude='.DS_Store' --owner=0 --group=0 -C "$bundle" -czf "$output/marble-native-modem.tar.gz" .
(cd "$output" && sha256sum marble-native-modem.tar.gz > SHA256SUMS)
