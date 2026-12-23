#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
kernel=$(realpath -e -- "${1:?prepared native 7.2.8 kernel}")
base=$(realpath -e -- "${2:?r56 aw88261.c and aw88261.h source directory}")
out=$(realpath -m -- "${3:?output directory}")
[ "$(make -s -C "$kernel" LLVM=-19 kernelrelease)" = 7.2.8 ]
printf '%s  %s\n' \
 0a6609bbb27ddef96a45954e274e050cb8a9c7d20ba152b5dc3f3f649ba2dab7 "$base/aw88261.c" \
 3bd71190c951ab44fec6b77a65a1dabc8a5b2fb58864c59a75e73ff103f4208b "$base/aw88261.h" | sha256sum -c --strict
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp "$base/aw88261.c" "$base/aw88261.h" "$work/"
mkdir "$work/aw88395"
cp "$kernel"/sound/soc/codecs/aw88395/*.h "$work/aw88395/"
patch --batch --forward -p4 -d "$work" < "$here/aw88263s-register-map.patch"
python3 "$here/validate-registers.py" "$work/aw88261.c" "$work/aw88261.h"
printf 'obj-m += snd-soc-aw88261.o\nsnd-soc-aw88261-y := aw88261.o\n' > "$work/Makefile"
make -C "$kernel" M="$work" LLVM=-19 W=1 modules
[ "$(modinfo -F version "$work/snd-soc-aw88261.ko")" = r56.aw88263s1 ]
[ "$(modinfo -F vermagic "$work/snd-soc-aw88261.ko")" = '7.2.8 SMP preempt mod_unload aarch64' ]
mkdir -p -- "$out"
install -m644 "$work/snd-soc-aw88261.ko" "$out/snd-soc-aw88261.ko"
sha256sum "$out/snd-soc-aw88261.ko"
printf 'aw88263s_module_build=ready|kernel=7.2.8|driver=r56.aw88263s1|register_tests=passed\n'
