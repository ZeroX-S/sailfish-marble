#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
kernel=$(realpath -e -- "${1:?prepared native 7.2.8 kernel}")
baseline=$(realpath -e -- "${2:?exact accepted AW3 source directory}")
out=$(realpath -m -- "${3:?new output directory}")
[ ! -e "$out" ]
printf '%s  %s\n' \
 974636622debee1d29d8aa1b7d5527ac6fb42383d941e1058d66e6a5c530f064 "$kernel/Module.symvers" \
 6d83f96041c034a674397aea9ebfe39a74cc283b64a1ae7a8578a6cc3aced3f2 "$kernel/.config" | sha256sum -c --strict
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
python3 "$here/apply-v9-codec.py" "$baseline" "$work/source"
mkdir "$work/source/aw88395"
cp "$kernel"/sound/soc/codecs/aw88395/*.h "$work/source/aw88395/"
printf 'obj-m += snd-soc-aw88261.o\nsnd-soc-aw88261-y := aw88261.o\n' > "$work/source/Makefile"
make -C "$kernel" M="$work/source" LLVM=-19 W=1 \
 "KCFLAGS=-ffile-prefix-map=$work/source=/usr/src/marble-v9-lifecycle" modules
[ "$(modinfo -F version "$work/source/snd-soc-aw88261.ko")" = r56.aw88263s4-v9 ]
[ "$(modinfo -F vermagic "$work/source/snd-soc-aw88261.ko")" = '7.2.8 SMP preempt mod_unload aarch64' ]
mkdir -p "$out"
install -m644 "$work/source/snd-soc-aw88261.ko" "$out/"
for name in aw88261.c aw88261.h aw88263s-lifecycle.h aw88263s-v9-registers.h aw88263s-v9-gpio.h aw88263s-v9-pid2032.h;do
 install -m644 "$work/source/$name" "$out/"
done
llvm-nm-19 --undefined-only "$out/snd-soc-aw88261.ko" > "$out/module-imports.txt"
python3 - "$kernel/Module.symvers" "$out/module-imports.txt" <<'EXPORTS'
from pathlib import Path
import sys
exports={line.split()[1] for line in Path(sys.argv[1]).read_text().splitlines() if line.strip()}
imports={line.split()[-1] for line in Path(sys.argv[2]).read_text().splitlines() if line.strip()}
assert not imports-exports,sorted(imports-exports)
print('V9_codec_imports=ready|all_symbols=exported-exact-native-kernel')
EXPORTS
(cd "$out";sha256sum snd-soc-aw88261.ko aw88261.c aw88261.h aw88263s-lifecycle.h aw88263s-v9-registers.h aw88263s-v9-gpio.h aw88263s-v9-pid2032.h > SHA256SUMS)
printf 'V9_codec_build=ready|version=r56.aw88263s4-v9|native_LLVM19_W1=pass|Q6_machine=not-rebuilt|hardware_tests=not-run\n'
