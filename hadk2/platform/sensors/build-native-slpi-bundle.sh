#!/usr/bin/env bash
export COPYFILE_DISABLE=1
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
firmware=$(realpath "${1:?verified marble firmware FAT image required}")
module=$(realpath "${2:?matched sensors_ssc.ko required}")
symvers=$(realpath "${3:?matched kernel symbol table required}")
output=$(realpath -m "${4:?new SLPI bundle output directory required}")

[[ $(uname -m) == aarch64 ]]
digest=2f6b4fad6c9c5986e296602cbaccc59d3798d5ae24f5677a0960228d45f4116d
printf '%s  %s\n' "$digest" "$firmware" | sha256sum -c
extractor=$(command -v 7zz || command -v 7z)

build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
bundle=$build/bundle
mkdir -p "$bundle/modules"
"$extractor" x -y "-o$bundle" "$firmware" 'image/slpi2.*' 'image/slpir.jsn' 'image/slpius.jsn'
test -s "$bundle/image/slpi2.mdt"
install -m 0644 "$module" "$bundle/modules/sensors_ssc.ko"
python3 "$platform/../check-kernel-module-crcs.py" "$symvers" "$bundle/modules" --require-all
modinfo -F vermagic "$module" | cut -d' ' -f1 > "$bundle/kernel.release"
cc -O2 -Wall -Wextra -Werror -static "$platform/probe-ssc-timer.c" -o "$bundle/probe-ssc-timer"
install -m 0755 "$platform/probe-native-slpi.sh" "$bundle/"
(cd "$bundle" && sha256sum image/* modules/sensors_ssc.ko kernel.release probe-ssc-timer probe-native-slpi.sh > SHA256SUMS)
mkdir "$output"
tar --exclude='._*' --exclude='.DS_Store' --owner=0 --group=0 -C "$bundle" -czf "$output/marble-native-slpi.tar.gz" .
(cd "$output" && sha256sum marble-native-slpi.tar.gz > SHA256SUMS)
