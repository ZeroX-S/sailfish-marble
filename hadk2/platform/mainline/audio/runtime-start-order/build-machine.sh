#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
[ "$#" -eq 4 ] || { printf 'Usage: build-machine.sh KERNEL LIFECYCLE_INPUTS MACHINE_INPUTS OUTPUT\n' >&2;exit 2; }
here=$(cd -- "$(dirname -- "$0")" && pwd)
kernel=$(realpath -e -- "$1")
inputs=$(realpath -e -- "$2")
extra=$(realpath -e -- "$3")
out=$(realpath -m -- "$4")
[ "$(make -s -C "$kernel" LLVM=-19 kernelrelease)" = 7.2.8 ]
printf '%s  %s\n' \
 05f14324f57803f9a8151fc863eda63928d7ca486e0896e7e1a838541e9fb2de "$inputs/SHA256SUMS" \
 43f5f5f3b866aae84fca4b3ad39aa4648d9aa0afd21e6b6547d66eaf3df126b0 "$extra/SHA256SUMS" \
 974636622debee1d29d8aa1b7d5527ac6fb42383d941e1058d66e6a5c530f064 "$kernel/Module.symvers" \
 6d83f96041c034a674397aea9ebfe39a74cc283b64a1ae7a8578a6cc3aced3f2 "$kernel/.config" | sha256sum -c --strict
(cd "$inputs";sha256sum -c --strict SHA256SUMS)
(cd "$extra";sha256sum -c --strict SHA256SUMS)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp "$extra/sc8280xp.c" "$work/sc8280xp.c"
cp -a "$inputs/native/qcom-headers/." "$work/"
patch --batch --forward --fuzz=0 -p4 -d "$work" < "$here/../start-order/marble-media-start-order.patch"
printf '%s  %s\n' cb684a5f0eb550828d7c2e6e1af3fab7cd6f10d99c9cccf727664562d05f74f1 "$work/sc8280xp.c" | sha256sum -c --strict
cp "$work/sc8280xp.c" "$work/sc8280xp.release4.c"
patch --batch --forward --fuzz=0 -p4 -d "$work" < "$here/marble-runtime-start-order.patch"
python3 "$here/validate-runtime-registration.py" "$work/sc8280xp.c" \
 "$work/sc8280xp.release4.c" "$extra/soc-pcm.c" "$kernel/sound/soc/soc-core.c" \
 "$kernel/sound/soc/soc-topology.c" --cc cc
printf 'obj-m += snd-soc-sc8280xp.o\nsnd-soc-sc8280xp-y := sc8280xp.o\n' > "$work/Makefile"
make -C "$kernel" M="$work" LLVM=-19 W=1 \
 "KCFLAGS=-ffile-prefix-map=$work=/usr/src/marble-native-audio-lifecycle" modules
[ "$(modinfo -F version "$work/snd-soc-sc8280xp.ko")" = r56.media-start2 ]
[ "$(modinfo -F vermagic "$work/snd-soc-sc8280xp.ko")" = '7.2.8 SMP preempt mod_unload aarch64' ]
mkdir -p "$out"
install -m644 "$work/snd-soc-sc8280xp.ko" "$out/"
install -m644 "$work/sc8280xp.c" "$out/"
llvm-nm-19 --undefined-only "$work/snd-soc-sc8280xp.ko" > "$out/machine-imports.txt"
python3 - "$kernel/Module.symvers" "$out/machine-imports.txt" <<'PY'
from pathlib import Path
import sys
exports={line.split()[1] for line in Path(sys.argv[1]).read_text().splitlines() if line.split()}
imports={line.split()[-1] for line in Path(sys.argv[2]).read_text().splitlines() if line.split()}
assert not imports-exports,sorted(imports-exports)
print("runtime_machine_imports=ready|all_symbols=exported-matching-kernel")
PY
(cd "$out";sha256sum snd-soc-sc8280xp.ko sc8280xp.c > SHA256SUMS)
printf 'runtime_media_order_build=ready|machine=r56.media-start2|registration_fixture=18-groups|AW_and_Q6=not-rebuilt|acoustic_verdict=not-tested\n'
